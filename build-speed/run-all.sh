#!/usr/bin/env bash
# Runs the benchmark in waves: wave n builds stream-n, langchain-n and eve-n at
# once, so the three frameworks always share the machine under the same load,
# and no two Stream runs use the Stream app at the same time. Defaults to 1 wave.
#
#   MODEL=<id> run-all.sh [first wave] [last wave]
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
first=${1:-1}
last=${2:-$first}

for n in $(seq "$first" "$last"); do
  echo "wave $n started $(date -u +%H:%M:%SZ)"
  for fw in stream langchain eve; do
    "$HERE/run.sh" "$fw" "$n" > "$HERE/runs/$fw-$n.log" 2>&1 &
    sleep 20
  done
  wait
  echo "wave $n finished $(date -u +%H:%M:%SZ)"
done
