#!/usr/bin/env bash
# Creates three dedicated-vCPU Debian 12 client VMs (default c3-standard-4, available in
# us-east4, us-west2, and europe-west4). voicebench is a static binary, so they need nothing installed.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${GCP_PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
client_machine_type="${GCP_CLIENT_MACHINE_TYPE:-c3-standard-4}"
mkdir -p "$here/state"
: > "$here/state/gcp.env"

gcloud compute networks create voicebench-clients --project "$project" --subnet-mode auto --quiet >/dev/null
gcloud compute firewall-rules create voicebench-clients-allow-iap-ssh --project "$project" --network voicebench-clients \
  --source-ranges 35.235.240.0/20 --allow tcp:22 --quiet >/dev/null

for zone in us-east4-a us-west2-a europe-west4-a; do
  region="${zone%-*}"
  name="voicebench-client-$region"
  gcloud compute instances create "$name" --project "$project" --zone "$zone" \
    --machine-type "$client_machine_type" --network voicebench-clients --image-family debian-12 --image-project debian-cloud \
    --boot-disk-type pd-balanced --boot-disk-size 10GB --labels purpose=voicebench --quiet >/dev/null
  ip="$(gcloud compute instances describe "$name" --project "$project" --zone "$zone" \
    --format 'value(networkInterfaces[0].accessConfigs[0].natIP)')"
  key="$(tr '-' '_' <<<"$region" | tr '[:lower:]' '[:upper:]')"
  printf '%s_NAME=%s\n%s_ZONE=%s\n%s_IP=%s\n' "$key" "$name" "$key" "$zone" "$key" "$ip" >> "$here/state/gcp.env"
  echo "created $name ($client_machine_type) in $zone at $ip"
done
echo "GCP_PROJECT=$project" >> "$here/state/gcp.env"
