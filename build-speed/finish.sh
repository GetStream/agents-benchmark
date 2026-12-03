#!/usr/bin/env bash
# Ends a run: stops what its agent left running, empties the Stream app of
# what a Stream run created, writes timing.json and archives the run.
#
#   finish.sh <framework> <n> <start epoch> <end epoch> <agent exit code>
set -uo pipefail
FRAMEWORK=$1 N=$2 START=$3 END=$4 EXIT=$5
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
RUN="$FRAMEWORK-$N"
DIR="$BENCH_ROOT/runs/$RUN"
STATE="$DIR/state"
BASE=$(jq -r .port_base "$STATE/run.json")

for p in $(seq "$BASE" $((BASE + 9))); do
  for pid in $(lsof -t -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null); do
    [ "$pid" != $$ ] && kill "$pid" 2>/dev/null
  done
done
if [ "$FRAMEWORK" = stream ]; then
  (set -a; source <(grep -E '^STREAM_API_(KEY|SECRET)=' "$BENCH_ROOT/secrets.env"); set +a
   "$HERE/stream-reset.sh" "$(jq -r .started "$STATE/run.json")") > "$STATE/stream-reset.log" 2>&1
fi
"$HERE/summarize.sh" "$DIR" "$START" "$END" "$EXIT" > "$STATE/timing.json"
"$HERE/archive.sh" "$DIR" "$HERE/runs/$RUN"
echo "finished $RUN" >> "$STATE/runner.log"
jq -c '{framework, n, pass, build_minutes, wall_minutes, acceptance_attempts}' "$STATE/timing.json"
