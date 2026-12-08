#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY from .env if not already provided in the environment.
if [[ -z "${OPENAI_API_KEY:-}" && -f "$ROOT_DIR/.env" ]]; then
  OPENAI_API_KEY="$(grep -E '^OPENAI_API_KEY=' "$ROOT_DIR/.env" | head -n1 | cut -d'=' -f2-)"
  export OPENAI_API_KEY
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export EVE_TELEMETRY_DISABLED=1

if [[ -z "${EVE_PORT:-}" ]]; then
  EVE_PORT="$(node -e 'const net=require("net");const s=net.createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close();});')"
fi

# Start each run with a clean local workflow store so prior killed runs never replay.
rm -rf "$ROOT_DIR/eve-agent/.eve/.workflow-data"

EVE_PID=""
BACKEND_PID=""

cleanup() {
  local code=$?
  trap - INT TERM EXIT
  if [[ -n "$BACKEND_PID" ]]; then
    kill "$BACKEND_PID" 2>/dev/null || true
  fi
  if [[ -n "$EVE_PID" ]]; then
    kill "$EVE_PID" 2>/dev/null || true
  fi
  wait "$BACKEND_PID" 2>/dev/null || true
  wait "$EVE_PID" 2>/dev/null || true
  exit "$code"
}
trap cleanup INT TERM EXIT

# Start the compiled Vercel eve agent server on loopback.
(
  cd "$ROOT_DIR/eve-agent"
  exec env \
    PORT="$EVE_PORT" \
    ORDERS_API_URL="$ORDERS_API_URL" \
    OPENAI_API_KEY="$OPENAI_API_KEY" \
    EVE_TELEMETRY_DISABLED=1 \
    ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
EVE_PID=$!

# Start the Go backend (serves API on PORT and React web app on WEB_PORT).
(
  cd "$ROOT_DIR"
  exec env \
    PORT="$PORT" \
    WEB_PORT="$WEB_PORT" \
    BACKEND_URL="$BACKEND_URL" \
    EVE_URL="http://127.0.0.1:$EVE_PORT" \
    WEB_DIST="$ROOT_DIR/web/dist" \
    "$ROOT_DIR/bin/backend"
) &
BACKEND_PID=$!

# Keep running until killed or either process exits unexpectedly.
while kill -0 "$EVE_PID" 2>/dev/null && kill -0 "$BACKEND_PID" 2>/dev/null; do
  sleep 1
done

wait "$EVE_PID" 2>/dev/null || true
wait "$BACKEND_PID" 2>/dev/null || true
