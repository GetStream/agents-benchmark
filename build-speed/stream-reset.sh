#!/usr/bin/env bash
# Deletes what a Stream run created in the benchmark's Stream app (everything
# created at or after <since>), so the next Stream run does not start from it.
# Anything older is left alone. Reads STREAM_API_KEY and STREAM_API_SECRET from
# the environment.
#
#   stream-reset.sh <since, RFC 3339 UTC>
set -euo pipefail
since=$1
cd "$(mktemp -d)"

for kind in AgentConfig Simulation ScheduledTask Skill RouterConfig; do
  ids=$(getstream agents api "List${kind}s" \
    --jq "(if type == \"array\" then . else (.items // []) end) | .[] | select(.created_at >= \"$since\") | .id" | tr -d '"')
  for id in $ids; do
    if getstream agents api "Delete$kind" --id "$id" > /dev/null 2>&1; then
      echo "deleted $kind $id"
    else
      echo "could not delete $kind $id (already gone with its agent?)"
    fi
  done
done
