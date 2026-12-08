#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

# Load .env without overwriting variables already set by the caller.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if [[ "$line" == *=* ]]; then
      key="${line%%=*}"
      val="${line#*=}"
      key="${key#"${key%%[![:space:]]*}"}"
      key="${key%"${key##*[![:space:]]}"}"
      if [[ -n "$key" && -z "${!key+x}" ]]; then
        export "$key=$val"
      fi
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

if [[ -z "${AGENT_PORT:-}" ]]; then
  AGENT_PORT="$("$ROOT_DIR/agent/.venv/bin/python" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
fi
export AGENT_HOST="127.0.0.1"
export AGENT_PORT
export AGENT_URL="http://127.0.0.1:${AGENT_PORT}"

PIDS=()
cleanup() {
  local pid
  for pid in "${PIDS[@]:-}"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  for pid in "${PIDS[@]:-}"; do
    if [[ -n "$pid" ]]; then
      wait "$pid" 2>/dev/null || true
    fi
  done
}
trap cleanup INT TERM EXIT

# 1. Start LangChain agent service
"$ROOT_DIR/agent/.venv/bin/python" "$ROOT_DIR/agent/server.py" &
AGENT_PID=$!
PIDS+=("$AGENT_PID")

# 2. Start Go backend
"$ROOT_DIR/backend/server" &
BACKEND_PID=$!
PIDS+=("$BACKEND_PID")

# 3. Start Web server
node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!
PIDS+=("$WEB_PID")

# Keep running until killed or a child process exits unexpectedly
wait
