#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load .env credentials if present (without overriding env vars already set by caller).
if [ -f .env ]; then
  while IFS='=' read -r key val; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="$(echo "$key" | xargs)"
    if [ -z "${!key+x}" ]; then
      export "$key=$val"
    fi
  done < .env
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

# Ensure Go backend binary exists
if [ ! -x "$ROOT_DIR/backend/kitebase-backend" ]; then
  (cd "$ROOT_DIR/backend" && go build -o kitebase-backend .)
fi

# Ensure React web dist exists
if [ ! -f "$ROOT_DIR/web/dist/index.html" ]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

PIDS=()

cleanup() {
  for pid in "${PIDS[@]:-}"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}

trap cleanup EXIT INT TERM

"$ROOT_DIR/backend/kitebase-backend" &
PIDS+=($!)

node "$ROOT_DIR/web/server.mjs" &
PIDS+=($!)

# Keep running until one of the child processes exits or we receive a signal
wait -n "${PIDS[@]}" 2>/dev/null || wait
