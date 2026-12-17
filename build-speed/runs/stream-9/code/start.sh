#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load credentials from .env without overriding environment variables provided by the caller.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="${key// /}"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

if [[ ! -x "$ROOT_DIR/backend/server" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o server .)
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
  wait 2>/dev/null || true
}

trap cleanup INT TERM EXIT

"$ROOT_DIR/backend/server" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until one of the processes exits or start.sh is killed.
wait "$BACKEND_PID" "$WEB_PID"
