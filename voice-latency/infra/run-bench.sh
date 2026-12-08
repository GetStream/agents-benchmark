#!/usr/bin/env bash
# Runs the voice-latency benchmark from all 3 client regions (us-east4, us-west2, europe-west4):
#   1. RTC audio & video latency probes (sender -> Cloud SFU -> receiver)
#   2. Voice agent TTFA calls (interleaved Stream Agents vs LiveKit Agents)
# Collects all raw JSONL files and logs into reports/<date>/ and renders tables.md.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
bench="$(cd "$here/.." && pwd)"
repo="$(cd "$bench/.." && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"
# shellcheck disable=SC1091
source "$here/state/gcp.env"
if [ -n "${VOICEBENCH_ENV_FILE:-}" ] && [ -f "$VOICEBENCH_ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  source "$VOICEBENCH_ENV_FILE"
  set +a
fi

for var in OPENAI_API_KEY DEEPGRAM_API_KEY STREAM_API_KEY STREAM_API_SECRET LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET; do
  if [ -z "${!var:-}" ]; then
    echo "missing required env var: $var" >&2
    exit 1
  fi
done

out="$bench/reports/${REPORT_DATE:-$(date -u +%F)-us-east4}"
mkdir -p "$out"

my_ip="$(curl -4 -s https://api.ipify.org)"
"$here/firewall.sh" "$US_EAST4_IP" "$US_WEST2_IP" "$EUROPE_WEST4_IP" "$my_ip"

# Synthesize caller WAV clips once locally if not already generated.
if [ ! -f "$bench/audio/k01.wav" ]; then
  echo "synthesizing caller audio clips..."
  (cd "$bench" && go run ./cmd/voicebench prep-audio -config config.yaml -questions ../shared/questions.yaml -out audio)
fi

linux_bin="$(mktemp -d)/voicebench"
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$linux_bin" ./cmd/voicebench)

client_env="$(mktemp)"
trap 'rm -f "$client_env" "$linux_bin"' EXIT
chmod 600 "$client_env"
cat > "$client_env" <<ENV
STREAM_API_KEY=$STREAM_API_KEY
STREAM_API_SECRET=$STREAM_API_SECRET
LIVEKIT_URL=$LIVEKIT_URL
LIVEKIT_API_KEY=$LIVEKIT_API_KEY
LIVEKIT_API_SECRET=$LIVEKIT_API_SECRET
DEEPGRAM_API_KEY=$DEEPGRAM_API_KEY
ENV

regions="${REGIONS:-us-east4 us-west2 europe-west4}"
for region in $regions; do
  key="$(tr '-' '_' <<<"$region" | tr '[:lower:]' '[:upper:]')"
  name_var="${key}_NAME" zone_var="${key}_ZONE"
  name="${!name_var}" zone="${!zone_var}"

  gc() {
    local attempt
    for attempt in 1 2 3 4 5; do
      gcloud compute "$@" --project "$GCP_PROJECT" --zone "$zone" --tunnel-through-iap --quiet && return 0
      [ $? -eq 255 ] || return 1
      sleep 5
    done
    return 1
  }

  echo "=== running benchmark from $region ($name) ==="
  gc ssh "$name" --command "mkdir -p ~/audio"
  gc scp "$linux_bin" "$bench/config.yaml" "$repo/shared/questions.yaml" "$name:~/"
  gc scp "$client_env" "$name:~/.voicebench.env"
  gc scp "$bench"/audio/*.wav "$name:~/audio/"

  gc ssh "$name" --command "chmod 600 ~/.voicebench.env && chmod +x ~/voicebench && rm -f rtc-$region.jsonl voice-$region.jsonl run.log done
    nohup bash -c 'set -a; source ~/.voicebench.env; set +a
      ./voicebench rtc -config config.yaml -region $region -out rtc-$region.jsonl &&
      ./voicebench voice -config config.yaml -questions questions.yaml -audio audio -host $SERVER_IP -region $region -out voice-$region.jsonl
      rc=\$?; rm -f ~/.voicebench.env; echo \$rc > done' > run.log 2>&1 &"

  until gc ssh "$name" --command "test -f done" 2>/dev/null; do sleep 20; done
  gc ssh "$name" --command "tail -20 run.log; exit \$(cat done)"
  gc scp "$name:~/run.log" "$out/run-$region.log"
  gc scp "$name:~/rtc-$region.jsonl" "$out/rtc-$region.jsonl"
  gc scp "$name:~/voice-$region.jsonl" "$out/voice-$region.jsonl"
done

(cd "$bench" && go run ./cmd/voicebench report -dir "$out") > "$out/tables.md"
cat "$out/tables.md"
echo "results written to $out"
