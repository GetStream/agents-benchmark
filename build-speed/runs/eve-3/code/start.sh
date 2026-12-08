#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY (and any other unset defaults) from .env without overriding caller env.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="$(printf '%s' "$key" | tr -d '[:space:]')"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-5173}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

EVE_PORT="${EVE_PORT:-$(node -e 'const net=require("net");const s=net.createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close();});')}"
export EVE_URL="http://127.0.0.1:${EVE_PORT}"

EVE_PID=""
BACKEND_PID=""
WEB_PID=""

cleanup() {
  local pids=()
  [[ -n "$WEB_PID" ]] && pids+=("$WEB_PID")
  [[ -n "$BACKEND_PID" ]] && pids+=("$BACKEND_PID")
  [[ -n "$EVE_PID" ]] && pids+=("$EVE_PID")
  if [[ ${#pids[@]} -gt 0 ]]; then
    kill "${pids[@]}" 2>/dev/null || true
    wait "${pids[@]}" 2>/dev/null || true
  fi
}

trap cleanup INT TERM EXIT

(
  cd "$ROOT_DIR/eve-agent"
  exec ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
EVE_PID=$!

"$ROOT_DIR/backend/server" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until one of the processes exits or we receive a signal.
wait "$EVE_PID" "$BACKEND_PID" "$WEB_PID"
