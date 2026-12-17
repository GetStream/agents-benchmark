#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load OPENAI_API_KEY from .env if not already set in the environment
if [[ -z "${OPENAI_API_KEY:-}" && -f "$ROOT_DIR/.env" ]]; then
  OPENAI_API_KEY="$(grep -E '^OPENAI_API_KEY=' "$ROOT_DIR/.env" | head -n 1 | cut -d'=' -f2-)"
  export OPENAI_API_KEY
fi

PORT="${PORT:-21193}"
WEB_PORT="${WEB_PORT:-21194}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

RUN_DIR="$ROOT_DIR/.run"
mkdir -p "$RUN_DIR"
AGENT_PORT_FILE="$RUN_DIR/agent-${PORT}-$$.port"
rm -f "$AGENT_PORT_FILE"

export AGENT_PORT_FILE
export AGENT_PORT="0"
export WEB_DIST_DIR="$ROOT_DIR/web/dist"

AGENT_PID=""
BACKEND_PID=""
WEB_PID=""

cleanup() {
  for pid in "$WEB_PID" "$BACKEND_PID" "$AGENT_PID"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  rm -f "$AGENT_PORT_FILE"
}
trap cleanup EXIT INT TERM

# 1. Start LangChain agent service (binds ephemeral port, writes port to AGENT_PORT_FILE)
PYTHONPATH="$ROOT_DIR/agent" "$ROOT_DIR/agent/.venv/bin/python" "$ROOT_DIR/agent/server.py" &
AGENT_PID=$!

# 2. Start Go backend (/health, /chat)
"$ROOT_DIR/bin/backend" &
BACKEND_PID=$!

# 3. Start Web server serving built React app + dynamic /config.js
"$ROOT_DIR/bin/webserver" &
WEB_PID=$!

wait
