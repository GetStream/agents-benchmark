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

run_id="${RUN_ID:-$(date -u +%Y%m%dT%H%M%SZ)-$$}"
started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
out="$bench/reports/${REPORT_DATE:-$(date -u +%F)-us-east4}"
mkdir -p "$out"

bin_dir="$(mktemp -d)"
client_env="$(mktemp)"
trap 'rm -rf "$client_env" "$bin_dir"' EXIT

my_ip="$(curl -4 -s https://api.ipify.org)"
"$here/firewall.sh" "$US_EAST4_IP" "$US_WEST2_IP" "$EUROPE_WEST4_IP" "$my_ip"

# Verify every knowledge question clip exists before skipping prep-audio.
missing_clips="$(python3 - "$repo/shared/questions.yaml" "$bench/audio" <<'PY'
import pathlib, sys
qpath, adir = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
cur_id, in_knowledge = None, False
for raw in qpath.read_text(encoding="utf-8").splitlines():
    s = raw.strip()
    if s.startswith("- id:"):
        cur_id = s.split(":", 1)[1].strip()
        in_knowledge = False
    elif s.startswith("category:") and s.split(":", 1)[1].strip() == "knowledge":
        in_knowledge = True
        if cur_id and not (adir / f"{cur_id}.wav").is_file():
            print(cur_id)
PY
)"
if [ -n "$missing_clips" ]; then
  echo "synthesizing caller audio clips (missing: $(tr '\n' ' ' <<<"$missing_clips"))..."
  (cd "$bench" && go run ./cmd/voicebench prep-audio -config config.yaml -questions ../shared/questions.yaml -out audio)
fi

stream_bin="$bin_dir/voicebench-stream"
livekit_bin="$bin_dir/voicebench-livekit"
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$stream_bin" ./cmd/voicebench)
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -modfile=go.livekit.mod -tags livekit -o "$livekit_bin" ./cmd/voicebench)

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
voice_calls="${VOICE_CALLS:-$(yaml_int voice calls 50)}"
voice_warmup="${VOICE_WARMUP:-$(yaml_int voice warmup 2)}"
num_questions="$(python3 - "$repo/shared/questions.yaml" <<'PY'
import pathlib, sys
count, cur_id = 0, None
for raw in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    s = raw.strip()
    if s.startswith("- id:"):
        cur_id = s.split(":", 1)[1].strip()
    elif s.startswith("category:") and s.split(":", 1)[1].strip() == "knowledge" and cur_id:
        count += 1
print(max(count, 1))
PY
)"
rtc_join_trials="${RTC_JOIN_TRIALS:-$(yaml_int rtc join_trials 12)}"
max_region_wait="${MAX_REGION_WAIT_SECONDS:-3600}"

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

  rdir="runs/$run_id"
  echo "=== running benchmark from $region ($name, run=$run_id) ==="
  gc ssh "$name" --command "mkdir -p ~/$rdir/audio"
  gc scp "$stream_bin" "$livekit_bin" "$bench/config.yaml" "$repo/shared/questions.yaml" "$name:~/$rdir/"
  gc scp "$client_env" "$name:~/$rdir/.voicebench.env"
  gc scp "$bench"/audio/*.wav "$name:~/$rdir/audio/"

  gc ssh "$name" --command "chmod 600 ~/$rdir/.voicebench.env && chmod +x ~/$rdir/voicebench-stream ~/$rdir/voicebench-livekit && rm -f ~/$rdir/rtc-$region.jsonl ~/$rdir/voice-$region.jsonl ~/$rdir/run.log ~/$rdir/done
    nohup bash -c 'set -euo pipefail
      cd ~/$rdir
      trap \"rc=\\\$?; rm -f .voicebench.env; echo \\\$rc > done\" EXIT
      set -a; source .voicebench.env; set +a
      vendor_list=($vendors)
      n=\${#vendor_list[@]}

      # 1. RTC media probes (rotate starting vendor per region).
      for ((j=0; j<n; j++)); do
        v=\${vendor_list[(($region_idx + j) % n)]}
        ./voicebench-\$v rtc -config config.yaml -only \$v -region $region -append -out rtc-$region.jsonl
      done

      # 2. Independent interleaved RTC join+subscribe trials across both binaries.
      for ((i=0; i<$rtc_join_trials; i++)); do
        for ((j=0; j<n; j++)); do
          v=\${vendor_list[((i + j) % n)]}
          ./voicebench-\$v rtc -config config.yaml -only \$v -region $region -join-only -index \$i -append -out rtc-$region.jsonl
        done
      done

      # 3. Balanced AB/BA crossover voice TTFA calls across both binaries.
      router_args=()
      if [ -n \"\${STREAM_ROUTER_URL:-}\" ]; then
        router_args=(-router-url \"\$STREAM_ROUTER_URL\")
      fi
      for ((i=0; i<$voice_calls; i++)); do
        pass=0
        if [ \$i -ge $voice_warmup ]; then
          pass=\$(((i - $voice_warmup) / $num_questions))
        fi
        for ((j=0; j<n; j++)); do
          v=\${vendor_list[(((i + pass + j) % n))]}
          ./voicebench-\$v voice -config config.yaml -questions questions.yaml -audio audio -only \$v -region $region -host $SERVER_IP \"\${router_args[@]}\" -index \$i -append -out voice-$region.jsonl
        done
      done' > ~/$rdir/run.log 2>&1 &"

  waited=0
  until gc ssh "$name" --command "test -f ~/$rdir/done" 2>/dev/null; do
    sleep 20
    waited=$((waited + 20))
    if [ "$waited" -ge "$max_region_wait" ]; then
      echo "timed out waiting for $region ($name) run $run_id after ${max_region_wait}s" >&2
      gc ssh "$name" --command "tail -30 ~/$rdir/run.log || true" >&2 || true
      exit 1
    fi
  done
  gc ssh "$name" --command "tail -20 ~/$rdir/run.log; exit \$(cat ~/$rdir/done)"
  gc scp "$name:~/$rdir/run.log" "$out/run-$region.log"
  gc scp "$name:~/$rdir/rtc-$region.jsonl" "$out/rtc-$region.jsonl"
  gc scp "$name:~/$rdir/voice-$region.jsonl" "$out/voice-$region.jsonl"
  region_idx=$((region_idx + 1))
done

# Record reproducibility manifest for this run.
python3 - "$repo" "$bench" "$out" "$run_id" "$started_at" "$regions" "$vendors" <<'PY'
import hashlib, json, os, pathlib, subprocess, sys
repo, bench, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
def sha256(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else ""
def git(*args: str) -> str:
    try:
        return subprocess.check_output(["git", "-C", str(repo), *args], text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        return ""
audio_hashes = {p.name: sha256(p) for p in sorted((bench / "audio").glob("*.wav"))}
manifest = {
    "run_id": sys.argv[4],
    "started_at": sys.argv[5],
    "finished_at": subprocess.check_output(["date", "-u", "+%Y-%m-%dT%H:%M:%SZ"], text=True).strip(),
    "git_sha": git("rev-parse", "HEAD"),
    "git_dirty": bool(git("status", "--porcelain")),
    "va_commit": os.environ.get("VA_COMMIT", ""),
    "client_machine_type": os.environ.get("GCP_CLIENT_MACHINE_TYPE", "c3d-standard-4"),
    "regions": sys.argv[6].split(),
    "vendors": sys.argv[7].split(),
    "config_sha256": sha256(bench / "config.yaml"),
    "questions_sha256": sha256(repo / "shared" / "questions.yaml"),
    "audio_sha256": audio_hashes,
}
(out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
PY

(cd "$bench" && go run ./cmd/voicebench report -dir "$out") > "$out/tables.md"
cat "$out/tables.md"
echo "results written to $out"
