#!/usr/bin/env bash
# Deletes the two client VMs that infra/gcp-create.sh made, and their network.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/gcp.env"

gcloud compute instances delete "$US_WEST2_NAME" --project "$GCP_PROJECT" --zone "$US_WEST2_ZONE" --quiet
gcloud compute instances delete "$EUROPE_WEST4_NAME" --project "$GCP_PROJECT" --zone "$EUROPE_WEST4_ZONE" --quiet
gcloud compute firewall-rules delete chatbench-allow-iap-ssh --project "$GCP_PROJECT" --quiet
gcloud compute networks delete chatbench --project "$GCP_PROJECT" --quiet
echo "deleted $US_WEST2_NAME, $EUROPE_WEST4_NAME and the chatbench network"
