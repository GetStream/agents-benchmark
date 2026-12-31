#!/usr/bin/env bash
# Deletes the client VMs, firewall rule, and VPC network created by gcp-clients-create.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/gcp.env"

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
for region in US_EAST4 US_WEST2 EUROPE_WEST4; do
  name_var="${region}_NAME" zone_var="${region}_ZONE"
  delete_ok instances delete "${!name_var}" --project "$GCP_PROJECT" --zone "${!zone_var}" || failed=1
done
delete_ok firewall-rules delete voicebench-clients-allow-iap-ssh --project "$GCP_PROJECT" || failed=1
delete_ok networks delete voicebench-clients --project "$GCP_PROJECT" || failed=1
if [ "$failed" -ne 0 ]; then
  echo "one or more client resources failed to delete; keeping $here/state/gcp.env" >&2
  exit 1
fi
rm -f "$here/state/gcp.env"
echo "deleted voicebench client VMs and VPC"
