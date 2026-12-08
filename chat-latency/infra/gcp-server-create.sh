#!/usr/bin/env bash
# Creates the server VM on GCP: us-east4 (Northern Virginia), c3d-standard-8 (8 vCPU / 32 GB,
# AMD EPYC Genoa), Ubuntu 24.04, a public IP on its own VPC network, Docker, Node 24 and uv.
# Writes its details to infra/state/server.env.
#
#   GCP_PROJECT=my-project infra/gcp-server-create.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${GCP_PROJECT:-$(gcloud config get-value project 2>/dev/null)}"
zone="${GCP_SERVER_ZONE:-us-east4-a}"
region="${zone%-*}"
name="${GCP_SERVER_NAME:-chatbench-server}"
machine_type="${GCP_SERVER_MACHINE_TYPE:-c3d-standard-8}"
ssh_key="${SSH_PUBLIC_KEY:-$HOME/.ssh/id_ed25519.pub}"
my_ip="$(curl -4 -s https://api.ipify.org)"
mkdir -p "$here/state"

gcloud compute networks create chatbench-server --project "$project" --subnet-mode auto --quiet >/dev/null
gcloud compute firewall-rules create chatbench-server-allow-ssh --project "$project" --network chatbench-server \
  --source-ranges "$my_ip/32" --allow tcp:22 --quiet >/dev/null
gcloud compute firewall-rules create chatbench-server-allow-agents --project "$project" --network chatbench-server \
  --source-ranges "$my_ip/32" --allow tcp:8080,tcp:2024,tcp:3000 --quiet >/dev/null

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
  - curl -fsSL https://nodejs.org/dist/v24.11.1/node-v24.11.1-linux-x64.tar.xz | tar -xJ -C /usr/local --strip-components=1
  - sudo -u bench sh -c 'curl -LsSf https://astral.sh/uv/install.sh | sh'
  - touch /var/lib/cloud/chatbench-ready
EOF

gcloud compute instances create "$name" --project "$project" --zone "$zone" \
  --machine-type "$machine_type" --network chatbench-server \
  --image-family ubuntu-2404-lts-amd64 --image-project ubuntu-os-cloud \
  --boot-disk-type pd-balanced --boot-disk-size 100GB \
  --labels purpose=chatbench \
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
TURBOPUFFER_REGION=gcp-$region
EOF

echo "created $name ($machine_type) in $zone at $ip"
