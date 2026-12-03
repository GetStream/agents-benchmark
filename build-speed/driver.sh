#!/usr/bin/env bash
# Adopts runs whose run.sh is gone, detached from the shell that starts it, so
# an interrupted caller does not take the runs down with it.
#
#   driver.sh <framework>-<n>:<agent pid> ...
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
LOG="$BENCH_ROOT/driver.log"

if [ "${DRIVER_DETACHED:-}" != 1 ]; then
  DRIVER_DETACHED=1 nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' -- "$0" "$@" >> "$LOG" 2>&1 < /dev/null &
  echo $! > "$BENCH_ROOT/driver.pid"
  exit 0
fi

echo "driver $$ started $(date -u +%H:%M:%SZ): $*"
for spec in "$@"; do
  run=${spec%%:*} pid=${spec#*:}
  "$HERE/adopt.sh" "${run%-*}" "${run##*-}" "$pid" &
done
wait
echo "driver $$ finished $(date -u +%H:%M:%SZ)"
