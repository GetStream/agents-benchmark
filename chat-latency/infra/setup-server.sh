#!/usr/bin/env bash
# Puts the three agents on the Nebius VM and starts them, from this machine:
#   - Stream: the router from Vision-Agents at VA_COMMIT, built in Docker with Postgres and
#     Redis, then the agent directory synced to it
#   - LangChain: `langgraph dev` (the open-source Agent Server, in-memory) as a systemd unit
#   - eve: `eve build`, then `eve start` as a systemd unit
# Only shared/knowledge and shared/skills go to the VM, never shared/questions.yaml.
#
#   VISION_AGENTS=~/workspace/Vision-Agents infra/setup-server.sh
# OPENAI_API_KEY and TURBOPUFFER_API_KEY come from the environment or the Vision-Agents .env.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
bench="$(cd "$here/.." && pwd)"
repo="$(cd "$bench/.." && pwd)"
# shellcheck disable=SC1091
if [ -f "$here/state/server.env" ]; then
  source "$here/state/server.env"
else
  source "$here/state/nebius.env"
  SERVER_IP="$NEBIUS_IP"
  TURBOPUFFER_REGION="${TURBOPUFFER_REGION:-gcp-europe-west3}"
fi
turbopuffer_region="${TURBOPUFFER_REGION:-gcp-us-east4}"
vision_agents="${VISION_AGENTS:-$HOME/workspace/Vision-Agents}"
va_commit="${VA_COMMIT:-$(git -C "$vision_agents" rev-parse HEAD)}"
: "${OPENAI_API_KEY:=$(grep '^OPENAI_API_KEY=' "$vision_agents/.env" | cut -d= -f2-)}"
: "${TURBOPUFFER_API_KEY:=$(grep '^TURBOPUFFER_API_KEY=' "$vision_agents/.env" | cut -d= -f2-)}"
export OPENAI_API_KEY

ssh_opts=(-o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30)
remote() { ssh "${ssh_opts[@]}" "bench@$SERVER_IP" "$@"; }

echo "waiting for cloud-init on $SERVER_IP"
until remote test -f /var/lib/cloud/chatbench-ready 2>/dev/null; do sleep 10; done

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/bench/shared" "$stage/bench/chat-latency" "$stage/vision-agents"
cp -R "$repo/shared/knowledge" "$repo/shared/skills" "$stage/bench/shared/"
rsync -a --exclude node_modules --exclude .venv --exclude .eve --exclude .output --exclude bin \
  --exclude '.env' --exclude router.env --exclude reports --exclude infra/state --exclude .agent_sync \
  --exclude knowledge --exclude skills \
  "$bench/" "$stage/bench/chat-latency/"
git -C "$vision_agents" archive "$va_commit" acceleration | tar -x -C "$stage/vision-agents"
(cd "$bench" && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -o "$stage/bench/chat-latency/bin/chatbench" ./cmd/chatbench)
for dir in bench vision-agents; do
  rsync -az --delete --exclude router.env --exclude .env --exclude node_modules --exclude .venv \
    --exclude .eve --exclude .output --exclude .langgraph_api \
    -e "ssh ${ssh_opts[*]}" "$stage/$dir/" "bench@$SERVER_IP:/home/bench/$dir/"
done

agent_env="$(cd "$bench" && go run ./cmd/chatbench env -config config.yaml)"

remote bash -s <<EOF
set -euo pipefail
cd /home/bench/bench/chat-latency
echo "$va_commit" > VISION_AGENTS_COMMIT
bash agents/prepare.sh

kek="\$(grep -s '^ROUTER_DEV_KEK=' agents/stream/router.env | cut -d= -f2 || true)"
kek="\${kek:-\$(openssl rand -hex 32)}"
cat > agents/stream/router.env <<ENV
OPENAI_API_KEY=$OPENAI_API_KEY
ROUTER_DEV_KEK=\$kek
ROUTER_PUBLIC_URL=http://$SERVER_IP:8080
TURBOPUFFER_API_KEY=$TURBOPUFFER_API_KEY
TURBOPUFFER_REGION=$turbopuffer_region
ROUTER_LOG_LEVEL=info
ENV
cat > agents/langchain/.env <<'ENV'
$agent_env
ENV
cp agents/langchain/.env agents/eve/.env

(cd agents/stream && ROUTER_SRC=/home/bench/vision-agents/acceleration docker compose up -d --build)
until curl -s -o /dev/null http://127.0.0.1:8080/health; do sleep 2; done
./bin/chatbench stream-setup -router http://127.0.0.1:8080 -agent agents/stream/agent

(cd agents/langchain && ~/.local/bin/uv sync --frozen 2>/dev/null || ~/.local/bin/uv sync)
(cd agents/eve && npm ci && npx eve build)

sudo tee /etc/systemd/system/chatbench-langchain.service >/dev/null <<UNIT
[Unit]
Description=chatbench LangGraph server
After=network-online.target
[Service]
User=bench
WorkingDirectory=/home/bench/bench/chat-latency/agents/langchain
ExecStart=/home/bench/.local/bin/uv run --no-sync langgraph dev --host 0.0.0.0 --port 2024 --no-browser --no-reload
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
sudo tee /etc/systemd/system/chatbench-eve.service >/dev/null <<UNIT
[Unit]
Description=chatbench eve server
After=network-online.target
[Service]
User=bench
WorkingDirectory=/home/bench/bench/chat-latency/agents/eve
EnvironmentFile=/home/bench/bench/chat-latency/agents/eve/.env
Environment=PORT=3000
Environment=WORKFLOW_LOCAL_BASE_URL=http://127.0.0.1:3000
ExecStart=/usr/local/bin/npx eve start --host 0.0.0.0
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable chatbench-langchain chatbench-eve
sudo systemctl restart chatbench-langchain chatbench-eve
until curl -s -o /dev/null http://127.0.0.1:2024/ok; do sleep 2; done
until curl -s -o /dev/null http://127.0.0.1:3000/eve/v1/health; do sleep 2; done
echo "all three agents are up"
EOF
