#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load OPENAI_API_KEY from .env if not already provided in the environment,
# without clobbering PORT, WEB_PORT, BACKEND_URL, or ORDERS_API_URL.
if [ -z "${OPENAI_API_KEY:-}" ] && [ -f "$ROOT_DIR/.env" ]; then
  OPENAI_API_KEY="$(grep -E '^OPENAI_API_KEY=' "$ROOT_DIR/.env" | head -n 1 | cut -d '=' -f 2-)"
  export OPENAI_API_KEY
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export PYTHONUNBUFFERED=1

mkdir -p "$ROOT_DIR/.run"
AGENT_UDS=".run/agent-$$.sock"
rm -f "$AGENT_UDS"
export AGENT_UDS

AGENT_PID=""
BACKEND_PID=""
WEB_PID=""

cleanup() {
  local code=$?
  for pid in "$WEB_PID" "$BACKEND_PID" "$AGENT_PID"; do
    if [ -n "$pid" ]; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  rm -f "$AGENT_UDS"
  exit "$code"
}
trap cleanup INT TERM EXIT

# 1. Start the LangChain Python agent server on a private Unix domain socket
"$ROOT_DIR/.venv/bin/uvicorn" agent.server:app \
  --uds "$AGENT_UDS" \
  --host 127.0.0.1 \
  --log-level info &
AGENT_PID=$!

# 2. Start the Go backend server on $PORT
"$ROOT_DIR/backend/server" &
BACKEND_PID=$!

# 3. Start the static web server serving the React app on $WEB_PORT
WEB_DIST_DIR="$ROOT_DIR/web/dist" "$ROOT_DIR/backend/webserve" &
WEB_PID=$!

wait
