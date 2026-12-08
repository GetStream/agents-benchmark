#!/usr/bin/env bash
# Allows Stream router port 8080 on the server VM only from the listed client IPs.
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "usage: $0 <ip> [ip ...]" >&2
  exit 2
fi

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/server.env"
ssh_opts=(-o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30)

ranges="$(printf '%s/32,' "$@")"
ranges="${ranges%,}"
gcloud compute firewall-rules update voicebench-server-allow-router \
  --project "$SERVER_GCP_PROJECT" --source-ranges "$ranges" --quiet >/dev/null

ssh "${ssh_opts[@]}" "bench@$SERVER_IP" bash -s -- "$@" <<'EOF'
set -euo pipefail
sudo ufw --force reset >/dev/null
sudo ufw default deny incoming >/dev/null
sudo ufw default allow outgoing >/dev/null
sudo ufw allow 22/tcp >/dev/null
for ip in "$@"; do
  sudo ufw allow from "$ip" to any port 8080 proto tcp >/dev/null
done
sudo ufw --force enable >/dev/null

sudo iptables -F DOCKER-USER 2>/dev/null || true
for ip in "$@"; do
  sudo iptables -A DOCKER-USER -p tcp --dport 8080 -s "$ip" -j RETURN
done
sudo iptables -A DOCKER-USER -i docker0 -j RETURN
sudo iptables -A DOCKER-USER -i br-+ -j RETURN
sudo iptables -A DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
sudo iptables -A DOCKER-USER -p tcp --dport 8080 -j DROP
sudo iptables -A DOCKER-USER -j RETURN
EOF
echo "firewall updated on $SERVER_IP for: $*"
