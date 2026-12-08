#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Preserve caller-supplied runtime variables before loading credentials from .env
IN_PORT="${PORT:-}"
IN_WEB_PORT="${WEB_PORT:-}"
IN_BACKEND_URL="${BACKEND_URL:-}"
IN_ORDERS_API_URL="${ORDERS_API_URL:-}"

if [ -f "$ROOT_DIR/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

export PORT="${IN_PORT:-${PORT:-21014}}"
export WEB_PORT="${IN_WEB_PORT:-${WEB_PORT:-21015}}"
export BACKEND_URL="${IN_BACKEND_URL:-${BACKEND_URL:-http://localhost:$PORT}}"
export ORDERS_API_URL="${IN_ORDERS_API_URL:-${ORDERS_API_URL:-http://127.0.0.1:21013}}"
export AGENT_DIR="$ROOT_DIR/agents/kitebase-support"

if [ ! -x "$ROOT_DIR/bin/kitebase-backend" ]; then
  (cd "$ROOT_DIR/backend" && go build -o "$ROOT_DIR/bin/kitebase-backend" .)
fi

if [ ! -f "$ROOT_DIR/web/dist/index.html" ]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

BACKEND_PID=""
WEB_PID=""

cleanup() {
  if [ -n "$BACKEND_PID" ]; then
    kill "$BACKEND_PID" 2>/dev/null || true
  fi
  if [ -n "$WEB_PID" ]; then
    kill "$WEB_PID" 2>/dev/null || true
  fi
  wait "$BACKEND_PID" "$WEB_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

"$ROOT_DIR/bin/kitebase-backend" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

wait "$BACKEND_PID" "$WEB_PID"
