#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Preserve caller-supplied runtime variables while loading credentials from .env
CALLER_PORT="${PORT:-}"
CALLER_WEB_PORT="${WEB_PORT:-}"
CALLER_BACKEND_URL="${BACKEND_URL:-}"
CALLER_ORDERS_API_URL="${ORDERS_API_URL:-}"

if [ -f "$ROOT_DIR/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

export PORT="${CALLER_PORT:-${PORT:-8080}}"
export WEB_PORT="${CALLER_WEB_PORT:-${WEB_PORT:-3000}}"
export BACKEND_URL="${CALLER_BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${CALLER_ORDERS_API_URL:-${ORDERS_API_URL:-http://127.0.0.1:8090}}"

if [ ! -x "$ROOT_DIR/backend/kitebase-server" ]; then
  (cd "$ROOT_DIR/backend" && go build -o kitebase-server .)
fi

if [ ! -d "$ROOT_DIR/web/dist" ]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

"$ROOT_DIR/backend/kitebase-server" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

cleanup() {
  kill "$WEB_PID" "$BACKEND_PID" 2>/dev/null || true
  wait "$WEB_PID" "$BACKEND_PID" 2>/dev/null || true
}
trap cleanup SIGINT SIGTERM EXIT

# Keep running until killed or either child exits unexpectedly
wait "$BACKEND_PID" "$WEB_PID"
