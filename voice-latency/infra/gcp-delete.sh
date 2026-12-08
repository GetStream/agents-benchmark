#!/usr/bin/env bash
# Deletes the client VMs, firewall rule, and VPC network created by gcp-clients-create.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/gcp.env"

for region in US_EAST4 US_WEST2 EUROPE_WEST4; do
  name_var="${region}_NAME" zone_var="${region}_ZONE"
  gcloud compute instances delete "${!name_var}" --project "$GCP_PROJECT" --zone "${!zone_var}" --quiet >/dev/null 2>&1 || true
done
gcloud compute firewall-rules delete voicebench-clients-allow-iap-ssh --project "$GCP_PROJECT" --quiet >/dev/null 2>&1 || true
gcloud compute networks delete voicebench-clients --project "$GCP_PROJECT" --quiet >/dev/null 2>&1 || true
rm -f "$here/state/gcp.env"
echo "deleted voicebench client VMs and VPC"
