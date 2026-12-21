#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY (and any other unset defaults) from .env without overriding caller env vars
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="${key// /}"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

AGENT_SOCK="/tmp/kb-agent-${PORT}-$$.sock"
rm -f "$AGENT_SOCK"

AGENT_PID=""
BACKEND_PID=""
WEB_PID=""

cleanup() {
  local exit_code=$?
  trap - EXIT INT TERM
  for pid in "$WEB_PID" "$BACKEND_PID" "$AGENT_PID"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  for pid in "$WEB_PID" "$BACKEND_PID" "$AGENT_PID"; do
    if [[ -n "$pid" ]]; then
      wait "$pid" 2>/dev/null || true
    fi
  done
  rm -f "$AGENT_SOCK"
  exit "$exit_code"
}

trap cleanup EXIT INT TERM

# Build Go binaries automatically only if missing
if [[ ! -x "$ROOT_DIR/backend/bin/server" ]] || [[ ! -x "$ROOT_DIR/backend/bin/webserve" ]]; then
  mkdir -p "$ROOT_DIR/backend/bin"
  (cd "$ROOT_DIR/backend" && go build -o bin/server . && go build -o bin/webserve ./cmd/webserve)
fi

# 1. Start LangChain Python agent service over Unix domain socket
"$ROOT_DIR/agent/.venv/bin/uvicorn" \
  --app-dir "$ROOT_DIR/agent" \
  server:app \
  --uds "$AGENT_SOCK" \
  --log-level info &
AGENT_PID=$!

# 2. Start Go backend
AGENT_SOCKET="$AGENT_SOCK" \
  "$ROOT_DIR/backend/bin/server" &
BACKEND_PID=$!

# 3. Start Web static server serving React bundle + runtime /config.js
"$ROOT_DIR/backend/bin/webserve" -dir "$ROOT_DIR/web/dist" &
WEB_PID=$!

# Wait until any child exits or script receives termination signal
while true; do
  for pid in "$AGENT_PID" "$BACKEND_PID" "$WEB_PID"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" || true
      exit 1
    fi
  done
  sleep 0.5
done
