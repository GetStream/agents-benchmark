#!/usr/bin/env bash
# Starts the LangChain agent service, the Go backend and the web app.
# Runs until killed.
set -euo pipefail
cd "$(dirname "$0")"

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-5173}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

if [[ -z "${AGENT_PORT:-}" ]]; then
  AGENT_PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
fi
export AGENT_PORT
export AGENT_URL="http://127.0.0.1:$AGENT_PORT"

[[ -d agent/node_modules ]] || (cd agent && npm ci --silent)
[[ -d web/node_modules ]] || (cd web && npm ci --silent)
(cd web && npm run build --silent >/dev/null)
(cd backend && go build -o ../bin/backend .)

pids=()
cleanup() {
  trap - EXIT INT TERM
  kill "${pids[@]}" 2>/dev/null || true
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

node agent/server.js &
pids+=($!)
WEB_DIR="$PWD/web/dist" ./bin/backend &
pids+=($!)

while kill -0 "${pids[@]}" 2>/dev/null; do
  sleep 1
done
echo "a service exited; shutting down" >&2
exit 1
