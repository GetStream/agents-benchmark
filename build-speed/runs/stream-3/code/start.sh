#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Preserve caller-supplied runtime overrides before loading .env
_PORT="${PORT:-}"
_WEB_PORT="${WEB_PORT:-}"
_BACKEND_URL="${BACKEND_URL:-}"
_ORDERS_API_URL="${ORDERS_API_URL:-}"

if [[ -f "$ROOT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

export PORT="${_PORT:-${PORT:-8080}}"
export WEB_PORT="${_WEB_PORT:-${WEB_PORT:-3000}}"
export BACKEND_URL="${_BACKEND_URL:-${BACKEND_URL:-http://localhost:$PORT}}"
export ORDERS_API_URL="${_ORDERS_API_URL:-${ORDERS_API_URL:-http://127.0.0.1:8090}}"
export AGENT_DIR="$ROOT_DIR/agents/kitebase-support"

if [[ ! -x "$ROOT_DIR/backend/server" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o server .)
fi

if [[ ! -f "$ROOT_DIR/web/dist/index.html" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

BACKEND_PID=""
WEB_PID=""

cleanup() {
  local code=$?
  if [[ -n "$WEB_PID" ]]; then
    kill "$WEB_PID" 2>/dev/null || true
  fi
  if [[ -n "$BACKEND_PID" ]]; then
    kill "$BACKEND_PID" 2>/dev/null || true
  fi
  wait "$WEB_PID" "$BACKEND_PID" 2>/dev/null || true
  exit "$code"
}
trap cleanup EXIT INT TERM

"$ROOT_DIR/backend/server" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until killed or either child exits
while kill -0 "$BACKEND_PID" 2>/dev/null && kill -0 "$WEB_PID" 2>/dev/null; do
  sleep 1
done

wait "$BACKEND_PID" "$WEB_PID"
