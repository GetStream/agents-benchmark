#!/usr/bin/env bash
# Creates the two client VMs: e2-small, Debian 12, in us-west2 (Los Angeles) and
# europe-west4 (Netherlands). chatbench is a static binary, so they need nothing installed.
# They get a network of their own, reachable only by SSH through IAP.
#
#   GCP_PROJECT=my-project infra/gcp-create.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${GCP_PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
mkdir -p "$here/state"
: > "$here/state/gcp.env"

gcloud compute networks create chatbench --project "$project" --subnet-mode auto --quiet >/dev/null
gcloud compute firewall-rules create chatbench-allow-iap-ssh --project "$project" --network chatbench \
  --source-ranges 35.235.240.0/20 --allow tcp:22 --quiet >/dev/null

for zone in us-west2-a europe-west4-a; do
  region="${zone%-*}"
  name="chatbench-client-$region"
  gcloud compute instances create "$name" --project "$project" --zone "$zone" \
    --machine-type e2-small --network chatbench --image-family debian-12 --image-project debian-cloud \
    --boot-disk-size 10GB --labels purpose=chatbench --quiet >/dev/null
  ip="$(gcloud compute instances describe "$name" --project "$project" --zone "$zone" \
    --format 'value(networkInterfaces[0].accessConfigs[0].natIP)')"
  key="$(tr '-' '_' <<<"$region" | tr '[:lower:]' '[:upper:]')"
  printf '%s_NAME=%s\n%s_ZONE=%s\n%s_IP=%s\n' "$key" "$name" "$key" "$zone" "$key" "$ip" >> "$here/state/gcp.env"
  echo "created $name in $zone at $ip"
done
echo "GCP_PROJECT=$project" >> "$here/state/gcp.env"
