#!/usr/bin/env bash
# Deploys both voice agents on the us-east4 server VM:
#   - Stream Agents: acceleration/cmd/router at VA_COMMIT in Docker + Postgres 19 + Redis 7
#   - LiveKit Agents: livekit-agents[openai,deepgram,inworld] worker as a systemd unit
#
# Required env vars (or loaded from VOICEBENCH_ENV_FILE):
#   OPENAI_API_KEY, DEEPGRAM_API_KEY, INWORLD_API_KEY,
#   STREAM_API_KEY, STREAM_API_SECRET,
#   LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
bench="$(cd "$here/.." && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"
if [ -n "${VOICEBENCH_ENV_FILE:-}" ] && [ -f "$VOICEBENCH_ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  source "$VOICEBENCH_ENV_FILE"
  set +a
fi

only="${ONLY:-}"
req_vars=(OPENAI_API_KEY DEEPGRAM_API_KEY INWORLD_API_KEY STREAM_API_KEY STREAM_API_SECRET)
if [ "$only" != "stream" ]; then
  req_vars+=(LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET)
fi
for var in "${req_vars[@]}"; do
  if [ -z "${!var:-}" ]; then
    echo "missing required env var: $var" >&2
    exit 1
  fi
done

va_commit="${VA_COMMIT:-f6ffe36cfedd0ad7605ae70166e26459ea2b5315}"
ssh-keygen -R "$SERVER_IP" >/dev/null 2>&1 || true
ssh_opts=(-o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30)
remote() { ssh "${ssh_opts[@]}" "bench@$SERVER_IP" "$@"; }

echo "waiting for cloud-init on $SERVER_IP"
until remote test -f /var/lib/cloud/voicebench-ready 2>/dev/null; do sleep 10; done

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/bench/voice-latency" "$stage/vision-agents"

rsync -a --exclude .venv --exclude bin --exclude audio --exclude reports \
  --exclude infra/state --exclude '.env' --exclude router.env --exclude .agent_sync \
  "$bench/" "$stage/bench/voice-latency/"

if [ -n "${VISION_AGENTS:-}" ] && [ -d "$VISION_AGENTS/acceleration" ]; then
  if ! git -C "$VISION_AGENTS" rev-parse --verify "$va_commit^{commit}" >/dev/null 2>&1; then
    echo "commit $va_commit not found in VISION_AGENTS ($VISION_AGENTS)" >&2
    exit 1
  fi
  git -C "$VISION_AGENTS" archive "$va_commit" acceleration | tar -x -C "$stage/vision-agents"
else
  echo "fetching Vision-Agents acceleration/ at $va_commit..."
  git clone --filter=blob:none --no-checkout --depth 1 https://github.com/GetStream/Vision-Agents.git "$stage/va-repo"
  git -C "$stage/va-repo" fetch --depth 1 origin "$va_commit"
  git -C "$stage/va-repo" archive "$va_commit" acceleration | tar -x -C "$stage/vision-agents"
  rm -rf "$stage/va-repo"
fi

(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$stage/bench/voice-latency/bin/voicebench" ./cmd/voicebench)

for dir in bench vision-agents; do
  rsync -az --delete --exclude router.env --exclude .env --exclude .venv \
    -e "ssh ${ssh_opts[*]}" "$stage/$dir/" "bench@$SERVER_IP:/home/bench/$dir/"
done

remote bash -s <<EOF
set -euo pipefail
cd /home/bench/bench/voice-latency
echo "$va_commit" > VISION_AGENTS_COMMIT
bash agents/prepare.sh

kek="\$(grep -s '^ROUTER_DEV_KEK=' agents/stream/router.env | cut -d= -f2 || true)"
kek="\${kek:-\$(openssl rand -hex 32)}"
cat > agents/stream/router.env <<ENV
OPENAI_API_KEY=$OPENAI_API_KEY
DEEPGRAM_API_KEY=$DEEPGRAM_API_KEY
INWORLD_API_KEY=$INWORLD_API_KEY
STREAM_API_KEY=$STREAM_API_KEY
STREAM_API_SECRET=$STREAM_API_SECRET
ROUTER_DEV_KEK=\$kek
ROUTER_PUBLIC_URL=http://$SERVER_IP:8080
ROUTER_LOG_LEVEL=info
ENV
# Forward optional production flow-control and auth env vars when provided.
$(for var in GEMMA_BASE_URL GEMMA_API_KEY BASETEN_API_KEY ROUTER_SPECULATIVE_REPLIES ROUTER_UNIFIED_REPLIES ROUTER_FLOW_JUDGE ROUTER_CHORUS_ASR_URL ROUTER_CHORUS_ASR_API_KEY ROUTER_FLOOR_CONTROL_DEFAULT ROUTER_AUTH_MODE ROUTER_DEVELOPMENT ROUTER_LIMITS_MODE; do
  if [ -n "${!var:-}" ]; then
    printf 'echo %q >> agents/stream/router.env\n' "$var=${!var}"
  fi
done)
chmod 600 agents/stream/router.env

(cd agents/stream && ROUTER_SRC=/home/bench/vision-agents/acceleration docker compose --env-file router.env up -d --build)
ready=0
for _ in \$(seq 1 60); do
  if curl -fsS -o /dev/null http://127.0.0.1:8080/health; then
    ready=1
    break
  fi
  sleep 2
done
if [ "\$ready" -ne 1 ]; then
  echo "Stream router did not become healthy at http://127.0.0.1:8080/health" >&2
  exit 1
fi
STREAM_API_KEY=$(printf '%q' "$STREAM_API_KEY") \
STREAM_API_SECRET=$(printf '%q' "$STREAM_API_SECRET") \
STREAM_ROUTER_AUTH=$(printf '%q' "${STREAM_ROUTER_AUTH:-${ROUTER_AUTH_MODE:-}}") \
STREAM_ROUTER_API_KEY=$(printf '%q' "${STREAM_ROUTER_API_KEY:-}") \
STREAM_ROUTER_API_SECRET=$(printf '%q' "${STREAM_ROUTER_API_SECRET:-}") \
./bin/voicebench stream-setup -router http://127.0.0.1:8080 -agent agents/stream/agent

if [ "$only" != "stream" ]; then
  # Read shared pipeline settings and low-latency tuning directly from config.yaml.
  lk_pipeline_env="\$(python3 - <<'PY'
import pathlib
vals = {}
in_pipeline = False
for raw in pathlib.Path("config.yaml").read_text(encoding="utf-8").splitlines():
    stripped = raw.split("#", 1)[0].rstrip()
    if not stripped.strip():
        continue
    if not raw[:1].isspace():
        in_pipeline = stripped.strip() == "pipeline:"
        continue
    if not in_pipeline:
        continue
    line = stripped.strip()
    if ":" not in line:
        continue
    k, v = line.split(":", 1)
    vals[k.strip()] = v.strip().strip("'\"")
def get(k, d=""):
    return vals.get(k, d)
min_delay_s = float(get("min_endpointing_delay_ms", "0")) / 1000.0
print(f"VOICEBENCH_STT={get('stt', 'deepgram/flux-general-en')}")
print(f"VOICEBENCH_LLM={get('llm', 'openai/gpt-6-luna')}")
print(f"VOICEBENCH_TTS={get('tts', 'inworld/inworld-tts-2-flash')}")
print(f"VOICEBENCH_VOICE={get('voice', 'Ashley')}")
print(f"VOICEBENCH_TEMPERATURE={get('temperature', '0')}")
print(f"VOICEBENCH_MAX_TOKENS={get('max_tokens', '256')}")
print(f"VOICEBENCH_REASONING_EFFORT={get('reasoning_effort', 'none')}")
print(f"VOICEBENCH_OPENAI_API={get('openai_api', 'responses')}")
print(f"VOICEBENCH_EAGER_EOT_THRESHOLD={get('eager_eot_threshold', '0.4')}")
print(f"VOICEBENCH_MIN_ENDPOINTING_DELAY={min_delay_s}")
print(f"VOICEBENCH_PREEMPTIVE_GENERATION={get('preemptive_generation', 'true')}")
print(f"VOICEBENCH_TTS_BUFFER_CHARS={get('tts_buffer_char_threshold', '60')}")
print(f"VOICEBENCH_TTS_MAX_DELAY_MS={get('tts_max_buffer_delay_ms', '500')}")
PY
)"
  cat > agents/livekit/.env <<ENV
LIVEKIT_URL=${LIVEKIT_URL:-}
LIVEKIT_API_KEY=${LIVEKIT_API_KEY:-}
LIVEKIT_API_SECRET=${LIVEKIT_API_SECRET:-}
OPENAI_API_KEY=$OPENAI_API_KEY
DEEPGRAM_API_KEY=$DEEPGRAM_API_KEY
INWORLD_API_KEY=$INWORLD_API_KEY
\$lk_pipeline_env
VOICEBENCH_AGENT_NAME=kitebase-voice
ENV
  chmod 600 agents/livekit/.env

  (cd agents/livekit && ~/.local/bin/uv sync --frozen)

  sudo tee /etc/systemd/system/voicebench-livekit.service >/dev/null <<UNIT
[Unit]
Description=voicebench LiveKit voice agent worker
After=network-online.target
[Service]
User=bench
WorkingDirectory=/home/bench/bench/voice-latency/agents/livekit
EnvironmentFile=/home/bench/bench/voice-latency/agents/livekit/.env
ExecStart=/home/bench/.local/bin/uv run --no-sync python agent.py start
Restart=always
RestartSec=3
[Install]
WantedBy=multi-user.target
UNIT

  sudo systemctl daemon-reload
  sudo systemctl enable voicebench-livekit
  sudo systemctl restart voicebench-livekit
  sleep 5
  sudo systemctl is-active --quiet voicebench-livekit
  echo "both Stream router and LiveKit worker are up"
else
  sudo systemctl stop voicebench-livekit 2>/dev/null || true
  echo "Stream router is up (ONLY=stream, stopped LiveKit worker if running)"
fi
EOF
