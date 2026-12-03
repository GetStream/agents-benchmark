#!/usr/bin/env bash
# Deletes the two client VMs that infra/gcp-create.sh made.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/gcp.env"

gcloud compute instances delete "$US_WEST2_NAME" --project "$GCP_PROJECT" --zone "$US_WEST2_ZONE" --quiet
gcloud compute instances delete "$EUROPE_WEST4_NAME" --project "$GCP_PROJECT" --zone "$EUROPE_WEST4_ZONE" --quiet
echo "deleted $US_WEST2_NAME and $EUROPE_WEST4_NAME"
