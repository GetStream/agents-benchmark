#!/usr/bin/env bash
# Takes over a run whose run.sh is gone while its agent still runs: stops the
# agent after a pass (as run.sh would), then finishes the run. With no pid,
# finishes a run whose agent has already exited.
#
#   adopt.sh <framework> <n> [agent pid]
set -uo pipefail
FRAMEWORK=$1 N=$2 PID=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
STATE="$BENCH_ROOT/runs/$FRAMEWORK-$N/state"
GRACE_AFTER_PASS=${GRACE_AFTER_PASS:-120}
start=$(date -j -u -f %Y-%m-%dT%H:%M:%SZ "$(jq -r .started "$STATE/run.json")" +%s)
cap_seconds=$(( $(jq -r .cap "$STATE/run.json" | tr -d h) * 3600 ))

if [ -n "$PID" ]; then
  echo "adopted agent $PID" >> "$STATE/runner.log"
  while kill -0 "$PID" 2>/dev/null; do
    if jq -e 'select(.pass)' "$STATE/attempts.jsonl" > /dev/null 2>&1; then
      sleep "$GRACE_AFTER_PASS"
      kill -TERM "$PID" 2>/dev/null
      break
    fi
    sleep 10
  done
  while kill -0 "$PID" 2>/dev/null; do sleep 5; done
  kill -TERM -- "-$PID" 2>/dev/null
  end=$(date +%s)
else
  end=$(stat -f %m "$STATE/transcript.jsonl")
fi

# The exit code of a process that is not our child is lost: a run that lasted
# its whole cap timed out, any other one ended on its own or after a pass.
exit_code=0
[ $((end - start)) -ge "$cap_seconds" ] && exit_code=124
"$HERE/finish.sh" "$FRAMEWORK" "$N" "$start" "$end" "$exit_code"
