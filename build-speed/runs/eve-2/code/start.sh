#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Preserve caller-supplied runtime environment variables
CALLER_PORT="${PORT:-}"
CALLER_WEB_PORT="${WEB_PORT:-}"
CALLER_BACKEND_URL="${BACKEND_URL:-}"
CALLER_ORDERS_API_URL="${ORDERS_API_URL:-}"
CALLER_OPENAI_API_KEY="${OPENAI_API_KEY:-}"

if [ -f "$ROOT_DIR/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

export PORT="${CALLER_PORT:-8080}"
export WEB_PORT="${CALLER_WEB_PORT:-5173}"
export BACKEND_URL="${CALLER_BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${CALLER_ORDERS_API_URL:-http://127.0.0.1:8090}"
if [ -n "$CALLER_OPENAI_API_KEY" ]; then
  export OPENAI_API_KEY="$CALLER_OPENAI_API_KEY"
fi
export EVE_TELEMETRY_DISABLED=1

# Pick an unused local port for the internal eve agent server
EVE_PORT="$(node -e '
const net = require("net");
const s = net.createServer();
s.listen(0, "127.0.0.1", () => {
  console.log(s.address().port);
  s.close();
});
')"

# Ensure build artifacts exist
if [ ! -d "$ROOT_DIR/eve-agent/.output" ]; then
  (cd "$ROOT_DIR/eve-agent" && npm run build)
fi
if [ ! -x "$ROOT_DIR/backend/server" ]; then
  (cd "$ROOT_DIR/backend" && go build -o server .)
fi
if [ ! -d "$ROOT_DIR/web/dist" ]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

PIDS=()

cleanup() {
  trap - EXIT INT TERM
  for pid in "${PIDS[@]:-}"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      # Kill child processes of the wrapper first (e.g., node spawned by npx/eve)
      pkill -P "$pid" 2>/dev/null || true
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}

trap cleanup EXIT INT TERM

# 1. Start Vercel eve agent server on internal loopback port
(
  cd "$ROOT_DIR/eve-agent"
  exec env PORT="$EVE_PORT" HOST="127.0.0.1" EVE_SCHEDULES_DISABLED=1 \
    ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
EVE_PID=$!
PIDS+=("$EVE_PID")

# 2. Start Go backend talking to the internal eve server
(
  cd "$ROOT_DIR/backend"
  exec env PORT="$PORT" EVE_URL="http://127.0.0.1:${EVE_PORT}" ./server
) &
BACKEND_PID=$!
PIDS+=("$BACKEND_PID")

# 3. Start React web app server
(
  cd "$ROOT_DIR/web"
  exec env WEB_PORT="$WEB_PORT" BACKEND_URL="$BACKEND_URL" node server.mjs
) &
WEB_PID=$!
PIDS+=("$WEB_PID")

# Keep running until killed or any child exits
wait
