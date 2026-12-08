#!/usr/bin/env bash
# Deletes the server VM, firewall rules, and VPC network created by gcp-server-create.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"

gcloud compute instances delete "$SERVER_NAME" --project "$SERVER_GCP_PROJECT" --zone "$SERVER_ZONE" --quiet >/dev/null 2>&1 || true
gcloud compute firewall-rules delete voicebench-server-allow-ssh voicebench-server-allow-router --project "$SERVER_GCP_PROJECT" --quiet >/dev/null 2>&1 || true
gcloud compute networks delete voicebench-server --project "$SERVER_GCP_PROJECT" --quiet >/dev/null 2>&1 || true
rm -f "$here/state/server.env"
echo "deleted voicebench server VM and VPC"
