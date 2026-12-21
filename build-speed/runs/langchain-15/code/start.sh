#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load .env without overriding env vars already provided by caller (e.g. acceptance/run.sh).
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="$(echo "$key" | xargs)"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

# Pick an unused local TCP port for the internal LangChain agent server.
AGENT_PORT="$("$ROOT_DIR/agent/.venv/bin/python" -c '
import socket
with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
    s.bind(("127.0.0.1", 0))
    print(s.getsockname()[1])
')"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL
export AGENT_URL="http://127.0.0.1:${AGENT_PORT}"

PIDS=()

cleanup() {
  trap - EXIT INT TERM
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 1. Start LangChain agent service
"$ROOT_DIR/agent/.venv/bin/uvicorn" agent.app:app \
  --host 127.0.0.1 \
  --port "$AGENT_PORT" \
  --log-level info &
PIDS+=($!)

# 2. Start Go backend (its /health returns 200 only once the LangChain agent is ready)
"$ROOT_DIR/bin/backend" &
PIDS+=($!)

# 3. Start React web app static server (injects dynamic BACKEND_URL via /config.js)
node "$ROOT_DIR/web/server.mjs" &
PIDS+=($!)

# Keep running until killed or any child exits
wait
