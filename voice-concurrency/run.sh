#!/usr/bin/env bash
# Ramps mocked voice agents against the accelerate-benchmark router with Vision-Agents'
# performance_benchmark/ at a pinned commit, and copies each ramp's report.json here.
#
#   voice-concurrency/run.sh <report-name> [runs] [start] [max] [hold]
#
# Needs kubectl on us-east1-acceleration, the router already pinned to one pod on one
# n4a-standard-4 node with that commit deployed (see the report's "Setup"), and
# STREAM_API_KEY and STREAM_API_SECRET in this repository's .env. Leaves the perfbench pod
# running: `kubectl delete -f performance_benchmark/cluster/perfbench.yaml` when done.
set -euo pipefail

commit=${VA_COMMIT:-0dbe921b49e8f921f1202c09fe25e562870f9e0f}
name=$1; runs=${2:-2}; start=${3:-1}; max=${4:-512}; hold=${5:-120s}

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
vision_agents="${VISION_AGENTS:-$HOME/workspace/Vision-Agents}"
out="$here/reports/$name"
work="$(mktemp -d)/vision-agents"

git -C "$vision_agents" fetch -q origin
git -C "$vision_agents" worktree add --detach "$work" "$commit" >/dev/null
trap 'git -C "$vision_agents" worktree remove --force "$work"' EXIT
# perfbench reads the Stream app from ../.env beside performance_benchmark/.
ln -s "$repo/.env" "$work/.env"

kubectl apply -f "$work/performance_benchmark/cluster/perfbench.yaml"
kubectl -n perfbench wait --for=condition=Ready pod/perfbench --timeout=15m
"$work/performance_benchmark/cluster/setup.sh"

mkdir -p "$out"
for run in $(seq 1 "$runs"); do
  "$work/performance_benchmark/cluster/run.sh" "$name-r$run" "$start" "$max" "$hold"
  cp "$work/performance_benchmark/out/$name-r$run/report.json" "$out/run$run.report.json"
  cp "$work/performance_benchmark/out/$name-r$run/report.md" "$out/run$run.md"
done
