#!/usr/bin/env bash
# Creates the benchmark server VM on GCP: us-east4 (Northern Virginia), c3d-standard-8
# (8 vCPU / 32 GB AMD EPYC Genoa), Ubuntu 24.04, Docker + uv. Both the Stream router and
# the LiveKit voice agent worker run on this VM.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${GCP_PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
zone="${GCP_SERVER_ZONE:-us-east4-a}"
region="${zone%-*}"
name="${GCP_SERVER_NAME:-voicebench-server}"
machine_type="${GCP_SERVER_MACHINE_TYPE:-c3d-standard-8}"
ssh_key="${SSH_PUBLIC_KEY:-$HOME/.ssh/id_ed25519.pub}"
my_ip="$(curl -4 -s https://api.ipify.org)"
mkdir -p "$here/state"

gcloud compute networks create voicebench-server --project "$project" --subnet-mode auto --quiet >/dev/null
gcloud compute firewall-rules create voicebench-server-allow-ssh --project "$project" --network voicebench-server \
  --source-ranges "$my_ip/32" --allow tcp:22 --quiet >/dev/null
gcloud compute firewall-rules create voicebench-server-allow-router --project "$project" --network voicebench-server \
  --source-ranges "$my_ip/32" --allow tcp:8080 --quiet >/dev/null

cloud_init_file="$(mktemp)"
trap 'rm -f "$cloud_init_file"' EXIT
cat > "$cloud_init_file" <<EOF
#cloud-config
users:
  - name: bench
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    groups: [docker]
    ssh_authorized_keys:
      - $(cat "$ssh_key")
package_update: true
packages: [docker.io, docker-compose-v2, docker-buildx, jq, git, rsync, ufw, build-essential]
runcmd:
  - usermod -aG docker bench
  - sudo -u bench sh -c 'curl -LsSf https://astral.sh/uv/install.sh | sh'
  - touch /var/lib/cloud/voicebench-ready
EOF

gcloud compute instances create "$name" --project "$project" --zone "$zone" \
  --machine-type "$machine_type" --network voicebench-server \
  --image-family ubuntu-2404-lts-amd64 --image-project ubuntu-os-cloud \
  --boot-disk-type pd-balanced --boot-disk-size 100GB \
  --labels purpose=voicebench \
  --metadata-from-file "user-data=$cloud_init_file" --quiet >/dev/null

ip="$(gcloud compute instances describe "$name" --project "$project" --zone "$zone" \
  --format 'value(networkInterfaces[0].accessConfigs[0].natIP)')"

cat > "$here/state/server.env" <<EOF
SERVER_PROVIDER=gcp
SERVER_IP=$ip
SERVER_NAME=$name
SERVER_ZONE=$zone
SERVER_REGION=gcp-$region
SERVER_MACHINE_TYPE=$machine_type
SERVER_GCP_PROJECT=$project
EOF

echo "created $name ($machine_type) in $zone at $ip"
