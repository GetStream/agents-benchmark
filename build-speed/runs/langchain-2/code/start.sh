#!/usr/bin/env bash
# Starts the LangChain agent service, the Go backend (API on $PORT) and the web app (on $WEB_PORT).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

if [ -f .env ]; then
  set -a; . ./.env; set +a
fi
export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-5173}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

[ -d agent/node_modules ] || (cd agent && npm ci --no-audit --no-fund)
if [ ! -f web/dist/index.html ]; then
  [ -d web/node_modules ] || (cd web && npm ci --no-audit --no-fund)
  (cd web && npm run build)
fi
(cd backend && go build -o server .)

RUNDIR="$(mktemp -d /tmp/kitebase.XXXXXX)"
export AGENT_SOCKET="$RUNDIR/agent.sock"
export WEB_DIST="$ROOT/web/dist"

pids=()
cleanup() {
  trap - EXIT INT TERM
  for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
  rm -rf "$RUNDIR"
}
trap cleanup EXIT INT TERM

node agent/server.js &
pids+=($!)
for _ in $(seq 1 100); do [ -S "$AGENT_SOCKET" ] && break; sleep 0.1; done

backend/server &
pids+=($!)

while true; do
  for p in "${pids[@]}"; do
    kill -0 "$p" 2>/dev/null || exit 1
  done
  sleep 1
done
