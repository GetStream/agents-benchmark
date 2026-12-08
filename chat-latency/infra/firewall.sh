#!/usr/bin/env bash
# Opens the agents' ports on the Nebius VM to the given addresses only (the client VMs and
# this machine). Docker-published ports skip ufw, so the router's port is also closed in
# the DOCKER-USER chain.
#
#   infra/firewall.sh 1.2.3.4 5.6.7.8
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
if [ -f "$here/state/server.env" ]; then
  source "$here/state/server.env"
else
  source "$here/state/nebius.env"
  SERVER_IP="$NEBIUS_IP"
  SERVER_PROVIDER=nebius
fi
allowed=("$@")

if [ "${SERVER_PROVIDER:-nebius}" = "gcp" ]; then
  ranges="$(printf '%s/32,' "${allowed[@]}")"
  gcloud compute firewall-rules update chatbench-server-allow-agents \
    --project "$SERVER_GCP_PROJECT" --source-ranges "${ranges%,}" --quiet >/dev/null
fi

ssh -o StrictHostKeyChecking=accept-new "bench@$SERVER_IP" sudo bash -s -- "${allowed[@]}" <<'EOF'
set -euo pipefail
ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
for address in "$@"; do
  for port in 2024 3000; do ufw allow from "$address" to any port "$port" proto tcp >/dev/null; done
done
ufw --force enable >/dev/null

iptables -F DOCKER-USER
for address in "$@"; do
  iptables -A DOCKER-USER -p tcp --dport 8080 -s "$address" -j RETURN
done
iptables -A DOCKER-USER -p tcp --dport 8080 -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
iptables -A DOCKER-USER -p tcp --dport 8080 -i "$(ip route show default | awk '{print $5; exit}')" -j DROP
iptables -A DOCKER-USER -j RETURN
echo "ports 8080, 2024 and 3000 open to: $*"
EOF
