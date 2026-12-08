#!/usr/bin/env bash
# Deletes the GCP server VM and its network, as recorded in infra/state/server.env.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"

gcloud compute instances delete "$SERVER_NAME" --project "$SERVER_GCP_PROJECT" --zone "$SERVER_ZONE" --quiet
gcloud compute firewall-rules delete chatbench-server-allow-ssh chatbench-server-allow-agents \
  --project "$SERVER_GCP_PROJECT" --quiet
gcloud compute networks delete chatbench-server --project "$SERVER_GCP_PROJECT" --quiet
echo "deleted $SERVER_NAME and the chatbench-server network"
