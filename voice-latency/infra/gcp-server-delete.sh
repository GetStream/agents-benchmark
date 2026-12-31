#!/usr/bin/env bash
# Deletes the server VM, firewall rules, and VPC network created by gcp-server-create.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"

delete_ok() {
  local out
  if out="$(gcloud compute "$@" --quiet 2>&1)"; then
    return 0
  fi
  if grep -qiE "was not found|NOT_FOUND" <<<"$out"; then
    return 0
  fi
  echo "delete failed: gcloud compute $* -> $out" >&2
  return 1
}

failed=0
delete_ok instances delete "$SERVER_NAME" --project "$SERVER_GCP_PROJECT" --zone "$SERVER_ZONE" || failed=1
delete_ok firewall-rules delete voicebench-server-allow-ssh voicebench-server-allow-router --project "$SERVER_GCP_PROJECT" || failed=1
delete_ok networks delete voicebench-server --project "$SERVER_GCP_PROJECT" || failed=1
if [ "$failed" -ne 0 ]; then
  echo "one or more server resources failed to delete; keeping $here/state/server.env" >&2
  exit 1
fi
rm -f "$here/state/server.env"
echo "deleted voicebench server VM and VPC"
