#!/usr/bin/env bash
# Runs the benchmark from both client VMs, one region after the other, and collects the raw
# results in reports/<date>/:
#   rtt-<region>-before.json, <region>.jsonl, rtt-<region>-after.json  from each client
#   direct.jsonl  the model alone, no tools, streamed from the Nebius VM
# Then renders REPORT.md's tables into reports/<date>/tables.md.
#
#   infra/run-bench.sh    (OPENAI_API_KEY from the environment or the Vision-Agents .env)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
bench="$(cd "$here/.." && pwd)"
repo="$(cd "$bench/.." && pwd)"
# shellcheck disable=SC1091
if [ -f "$here/state/server.env" ]; then
  source "$here/state/server.env"
else
  source "$here/state/nebius.env"
  SERVER_IP="$NEBIUS_IP"
  SERVER_REGION="nebius-vm"
fi
# shellcheck disable=SC1091
source "$here/state/gcp.env"
: "${OPENAI_API_KEY:=$(grep '^OPENAI_API_KEY=' "${VISION_AGENTS:-$HOME/workspace/Vision-Agents}/.env" | cut -d= -f2-)}"
out="$bench/reports/${REPORT_DATE:-$(date -u +%F)}"
mkdir -p "$out"

my_ip="$(curl -4 -s https://api.ipify.org)"
"$here/firewall.sh" "$US_WEST2_IP" "$EUROPE_WEST4_IP" "$my_ip"

linux_bin="$(mktemp -d)/chatbench"
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$linux_bin" ./cmd/chatbench)

for region in us-west2 europe-west4; do
  key="$(tr '-' '_' <<<"$region" | tr '[:lower:]' '[:upper:]')"
  name_var="${key}_NAME" zone_var="${key}_ZONE"
  name="${!name_var}" zone="${!zone_var}"
  # IAP sometimes fails to open the tunnel (ssh exits 255), so each short command is retried
  # and the run itself goes on in the background on the client, out of reach of a dropped tunnel.
  gc() {
    local attempt
    for attempt in 1 2 3 4 5; do
      gcloud compute "$@" --project "$GCP_PROJECT" --zone "$zone" --tunnel-through-iap --quiet && return 0
      [ $? -eq 255 ] || return 1
      sleep 5
    done
    return 1
  }

  gc scp "$linux_bin" "$bench/config.yaml" "$repo/shared/questions.yaml" "$name:~/"
  gc ssh "$name" --command "rm -f rtt-before.json rtt-after.json $region.jsonl run.log done
    nohup sh -c './chatbench rtt -config config.yaml -host $SERVER_IP -region $region -out rtt-before.json &&
      ./chatbench run -config config.yaml -questions questions.yaml -host $SERVER_IP -region $region -out $region.jsonl &&
      ./chatbench rtt -config config.yaml -host $SERVER_IP -region $region -out rtt-after.json; echo \$? > done' > run.log 2>&1 &"
  until gc ssh "$name" --command "test -f done" 2>/dev/null; do sleep 30; done
  gc ssh "$name" --command "tail -3 run.log; exit \$(cat done)"
  gc scp "$name:~/run.log" "$out/run-$region.log"
  gc scp "$name:~/$region.jsonl" "$out/$region.jsonl"
  gc scp "$name:~/rtt-before.json" "$out/rtt-$region-before.json"
  gc scp "$name:~/rtt-after.json" "$out/rtt-$region-after.json"
done

ssh_opts=(-o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30)
ssh "${ssh_opts[@]}" "bench@$SERVER_IP" "mkdir -p ~/direct-baseline"
scp "${ssh_opts[@]}" "$repo/shared/questions.yaml" "bench@$SERVER_IP:direct-baseline/"
ssh "${ssh_opts[@]}" "bench@$SERVER_IP" "cd ~/direct-baseline && OPENAI_API_KEY='$OPENAI_API_KEY' ~/bench/chat-latency/bin/chatbench direct \
  -config ~/bench/chat-latency/config.yaml -instructions ~/bench/chat-latency/agents/instructions.md \
  -questions questions.yaml -region '${SERVER_REGION:-server-vm}' -out direct.jsonl"
scp "${ssh_opts[@]}" "bench@$SERVER_IP:direct-baseline/direct.jsonl" "$out/direct.jsonl"
ssh "${ssh_opts[@]}" "bench@$SERVER_IP" "rm -rf ~/direct-baseline"

(cd "$bench" && go run ./cmd/chatbench report -dir "$out") > "$out/tables.md"
echo "results in $out"
