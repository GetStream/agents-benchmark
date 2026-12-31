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

only="${ONLY:-}"
case "$only" in
  stream|livekit) vendors="$only" ;;
  ""|stream,livekit|livekit,stream) vendors="stream livekit" ;;
  *) echo "invalid ONLY: $only" >&2; exit 1 ;;
esac

req_vars=(OPENAI_API_KEY DEEPGRAM_API_KEY STREAM_API_KEY STREAM_API_SECRET)
if [ "$only" != "stream" ]; then
  req_vars+=(LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET)
fi
for var in "${req_vars[@]}"; do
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

bin_dir="$(mktemp -d)"
stream_bin="$bin_dir/voicebench-stream"
livekit_bin="$bin_dir/voicebench-livekit"
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$stream_bin" ./cmd/voicebench)
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -modfile=go.livekit.mod -tags livekit -o "$livekit_bin" ./cmd/voicebench)

client_env="$(mktemp)"
trap 'rm -rf "$client_env" "$bin_dir"' EXIT
chmod 600 "$client_env"
cat > "$client_env" <<ENV
STREAM_API_KEY=$(printf '%q' "$STREAM_API_KEY")
STREAM_API_SECRET=$(printf '%q' "$STREAM_API_SECRET")
STREAM_ROUTER_URL=$(printf '%q' "${STREAM_ROUTER_URL:-}")
STREAM_ROUTER_API_KEY=$(printf '%q' "${STREAM_ROUTER_API_KEY:-}")
STREAM_ROUTER_API_SECRET=$(printf '%q' "${STREAM_ROUTER_API_SECRET:-}")
STREAM_ROUTER_AUTH=$(printf '%q' "${STREAM_ROUTER_AUTH:-${ROUTER_AUTH_MODE:-}}")
LIVEKIT_URL=$(printf '%q' "${LIVEKIT_URL:-}")
LIVEKIT_API_KEY=$(printf '%q' "${LIVEKIT_API_KEY:-}")
LIVEKIT_API_SECRET=$(printf '%q' "${LIVEKIT_API_SECRET:-}")
DEEPGRAM_API_KEY=$(printf '%q' "$DEEPGRAM_API_KEY")
ENV

yaml_int() {
  python3 - "$bench/config.yaml" "$1" "$2" "$3" <<'PY'
import sys, pathlib
section, key, default = sys.argv[2], sys.argv[3], sys.argv[4]
in_section = False
for raw in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    stripped = raw.split("#", 1)[0].rstrip()
    if not stripped.strip():
        continue
    if not raw[:1].isspace():
        in_section = stripped.strip() == f"{section}:"
        continue
    if not in_section:
        continue
    line = stripped.strip()
    if line.startswith(key + ":"):
        print(line.split(":", 1)[1].strip())
        sys.exit(0)
print(default)
PY
}
voice_calls="${VOICE_CALLS:-$(yaml_int voice calls 42)}"
rtc_join_trials="${RTC_JOIN_TRIALS:-$(yaml_int rtc join_trials 12)}"

regions="${REGIONS:-us-east4 us-west2 europe-west4}"
region_idx=0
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
  gc scp "$stream_bin" "$livekit_bin" "$bench/config.yaml" "$repo/shared/questions.yaml" "$name:~/"
  gc scp "$client_env" "$name:~/.voicebench.env"
  gc scp "$bench"/audio/*.wav "$name:~/audio/"

  gc ssh "$name" --command "chmod 600 ~/.voicebench.env && chmod +x ~/voicebench-stream ~/voicebench-livekit && rm -f rtc-$region.jsonl voice-$region.jsonl run.log done
    nohup bash -c 'trap \"rc=\\\$?; rm -f ~/.voicebench.env; echo \\\$rc > done\" EXIT
      set -a; source ~/.voicebench.env; set +a
      vendor_list=($vendors)
      n=\${#vendor_list[@]}

      # 1. RTC media probes (rotate starting vendor per region).
      for ((j=0; j<n; j++)); do
        v=\${vendor_list[(($region_idx + j) % n)]}
        ./voicebench-\$v rtc -config config.yaml -only \$v -region $region -append -out rtc-$region.jsonl || exit 1
      done

      # 2. Independent interleaved RTC join+subscribe trials across both binaries.
      for ((i=0; i<$rtc_join_trials; i++)); do
        for ((j=0; j<n; j++)); do
          v=\${vendor_list[((i + j) % n)]}
          ./voicebench-\$v rtc -config config.yaml -only \$v -region $region -join-only -index \$i -append -out rtc-$region.jsonl || exit 1
        done
      done

      # 3. Truly interleaved call-by-call voice TTFA across both binaries.
      router_args=()
      if [ -n \"\${STREAM_ROUTER_URL:-}\" ]; then
        router_args=(-router-url \"\$STREAM_ROUTER_URL\")
      fi
      for ((i=0; i<$voice_calls; i++)); do
        for ((j=0; j<n; j++)); do
          v=\${vendor_list[((i + j) % n)]}
          ./voicebench-\$v voice -config config.yaml -questions questions.yaml -audio audio -only \$v -region $region -host $SERVER_IP \"\${router_args[@]}\" -index \$i -append -out voice-$region.jsonl || exit 1
        done
      done' > run.log 2>&1 &"

  until gc ssh "$name" --command "test -f done" 2>/dev/null; do sleep 20; done
  gc ssh "$name" --command "tail -20 run.log; exit \$(cat done)"
  gc scp "$name:~/run.log" "$out/run-$region.log"
  gc scp "$name:~/rtc-$region.jsonl" "$out/rtc-$region.jsonl"
  gc scp "$name:~/voice-$region.jsonl" "$out/voice-$region.jsonl"
  region_idx=$((region_idx + 1))
done

(cd "$bench" && go run ./cmd/voicebench report -dir "$out") > "$out/tables.md"
cat "$out/tables.md"
echo "results written to $out"
