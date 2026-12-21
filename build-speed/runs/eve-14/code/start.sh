#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load .env without overriding already-set environment variables
if [ -f "$ROOT_DIR/.env" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
      ""|\#*) continue ;;
    esac
    key="${line%%=*}"
    val="${line#*=}"
    key="$(printf '%s' "$key" | xargs)"
    if [ -n "$key" ] && [ -z "${!key+x}" ]; then
      # Strip matching surrounding quotes if present
      if [[ "$val" == \"*\" && "$val" == *\" ]]; then
        val="${val:1:${#val}-2}"
      elif [[ "$val" == \'*\' && "$val" == *\' ]]; then
        val="${val:1:${#val}-2}"
      fi
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

# Pick a free internal loopback port for the eve agent server
EVE_PORT="$(node -e '
const net = require("node:net");
const srv = net.createServer();
srv.listen(0, "127.0.0.1", () => {
  const { port } = srv.address();
  srv.close(() => console.log(port));
});
')"

EVE_PID=""
GO_PID=""
WEB_PID=""

kill_tree() {
  local pid="$1"
  if [ -z "$pid" ]; then
    return
  fi
  local children
  children="$(pgrep -P "$pid" 2>/dev/null || true)"
  for child in $children; do
    kill_tree "$child"
  done
  kill "$pid" 2>/dev/null || true
}

cleanup() {
  trap - EXIT INT TERM
  kill_tree "$WEB_PID"
  kill_tree "$GO_PID"
  kill_tree "$EVE_PID"
  wait "$WEB_PID" "$GO_PID" "$EVE_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 1. Start Vercel eve agent server
(
  cd "$ROOT_DIR/eve-agent"
  export ORDERS_API_URL
  export WORKFLOW_LOCAL_BASE_URL="http://127.0.0.1:${EVE_PORT}"
  export EVE_SCHEDULES_DISABLED=1
  exec ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
EVE_PID=$!

# 2. Start Go backend
PORT="$PORT" EVE_URL="http://127.0.0.1:${EVE_PORT}" "$ROOT_DIR/backend/server" &
GO_PID=$!

# 3. Start React web app server
WEB_PORT="$WEB_PORT" BACKEND_URL="$BACKEND_URL" node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

wait
