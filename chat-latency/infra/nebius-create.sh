#!/usr/bin/env bash
# Creates the server VM on Nebius: eu-north1, cpu-d3 8 vCPU / 32 GB, Ubuntu 24.04, a public
# IP, Docker, Node 24 and uv. Writes its id and address to infra/state/nebius.env.
#
#   NEBIUS_PROJECT=project-... infra/nebius-create.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="${NEBIUS_PROJECT:-project-e00n9w6apr00wmxwj0021p}"
name="${NEBIUS_VM_NAME:-chatbench-server}"
ssh_key="${SSH_PUBLIC_KEY:-$HOME/.ssh/id_ed25519.pub}"
nebius="${NEBIUS:-nebius}"
mkdir -p "$here/state"

subnet="$($nebius vpc subnet list --parent-id "$project" --format json | jq -r '.items[0].metadata.id')"

disk="$($nebius compute disk create \
  --parent-id "$project" --name "$name-boot" \
  --type network_ssd --size-gibibytes 100 \
  --source-image-family-image-family ubuntu24.04-driverless \
  --format json | jq -r '.metadata.id')"

cloud_init="$(cat <<EOF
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
)"

instance="$($nebius compute instance create \
  --parent-id "$project" --name "$name" \
  --resources-platform cpu-d3 --resources-preset 8vcpu-32gb \
  --boot-disk-existing-disk-id "$disk" --boot-disk-attach-mode read_write \
  --network-interfaces "[{\"name\":\"eth0\",\"subnet_id\":\"$subnet\",\"ip_address\":{},\"public_ip_address\":{}}]" \
  --cloud-init-user-data "$cloud_init" \
  --format json)"

id="$(jq -r '.metadata.id' <<<"$instance")"
ip="$(jq -r '.status.network_interfaces[0].public_ip_address.address' <<<"$instance" | cut -d/ -f1)"
printf 'NEBIUS_INSTANCE_ID=%s\nNEBIUS_DISK_ID=%s\nNEBIUS_IP=%s\nNEBIUS_PROJECT=%s\n' "$id" "$disk" "$ip" "$project" > "$here/state/nebius.env"
echo "created $id at $ip (boot disk $disk)"
