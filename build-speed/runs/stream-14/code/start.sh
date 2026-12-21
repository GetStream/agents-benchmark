#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Preserve caller-provided runtime environment variables before loading .env.
CALLER_PORT="${PORT:-}"
CALLER_WEB_PORT="${WEB_PORT:-}"
CALLER_BACKEND_URL="${BACKEND_URL:-}"
CALLER_ORDERS_API_URL="${ORDERS_API_URL:-}"

if [[ -f "$ROOT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

export PORT="${CALLER_PORT:-${PORT:-21143}}"
export WEB_PORT="${CALLER_WEB_PORT:-${WEB_PORT:-21145}}"
export BACKEND_URL="${CALLER_BACKEND_URL:-${BACKEND_URL:-http://localhost:$PORT}}"
export ORDERS_API_URL="${CALLER_ORDERS_API_URL:-${ORDERS_API_URL:-http://127.0.0.1:21144}}"
export AGENT_NAME="${AGENT_NAME:-kitebase-support-s14}"

if [[ ! -x "$ROOT_DIR/bin/kitebase-backend" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o "$ROOT_DIR/bin/kitebase-backend" .)
fi

if [[ ! -d "$ROOT_DIR/web/dist" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

BACKEND_PID=""
WEB_PID=""

cleanup() {
  if [[ -n "$WEB_PID" ]]; then
    kill "$WEB_PID" 2>/dev/null || true
  fi
  if [[ -n "$BACKEND_PID" ]]; then
    kill "$BACKEND_PID" 2>/dev/null || true
  fi
  wait "$WEB_PID" "$BACKEND_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

"$ROOT_DIR/bin/kitebase-backend" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until one of the processes exits or we receive a signal.
while kill -0 "$BACKEND_PID" 2>/dev/null && kill -0 "$WEB_PID" 2>/dev/null; do
  sleep 1
done
