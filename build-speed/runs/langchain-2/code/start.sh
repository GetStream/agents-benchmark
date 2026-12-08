#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load .env defaults without overriding environment variables already set by the caller.
if [ -f "$ROOT_DIR/.env" ]; then
  while IFS='=' read -r key value; do
    case "$key" in
      ''|\#*) continue ;;
    esac
    if [ -z "${!key:-}" ]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
ORDERS_API_URL="${ORDERS_API_URL:-}"

# Ensure Go backend binary exists
if [ ! -x "$ROOT_DIR/backend/kitebase-backend" ]; then
  (cd "$ROOT_DIR/backend" && go build -o kitebase-backend .)
fi

# Ensure Web dist exists
if [ ! -f "$ROOT_DIR/web/dist/index.html" ]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

# Pick a free local port for the internal LangChain agent service
AGENT_PORT="$("$ROOT_DIR/agent/.venv/bin/python" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
export AGENT_URL="http://127.0.0.1:$AGENT_PORT"
export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

PIDS=()

cleanup() {
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}

trap cleanup INT TERM EXIT

# 1. Start LangChain agent service
"$ROOT_DIR/agent/.venv/bin/uvicorn" agent.server:app \
  --host 127.0.0.1 \
  --port "$AGENT_PORT" \
  --log-level info &
PIDS+=($!)

# 2. Start Go backend
"$ROOT_DIR/backend/kitebase-backend" &
PIDS+=($!)

# 3. Start React web app static server
node "$ROOT_DIR/web/serve.mjs" &
PIDS+=($!)

# Keep running until killed or a child process exits
wait
