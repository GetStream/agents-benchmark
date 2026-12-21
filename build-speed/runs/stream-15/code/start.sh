#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load .env without overwriting variables already provided by the caller (e.g. PORT, WEB_PORT, BACKEND_URL, ORDERS_API_URL).
if [ -f "$ROOT_DIR/.env" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    key="$(printf '%s' "$key" | tr -d '[:space:]')"
    if [ -n "$key" ] && [ -z "${!key:-}" ]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-21153}"
export WEB_PORT="${WEB_PORT:-21155}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export STREAM_AGENT_NAME="${STREAM_AGENT_NAME:-kitebase-support-s15}"

if [ ! -x "$ROOT_DIR/bin/server" ]; then
  go build -o "$ROOT_DIR/bin/server" ./cmd/server
fi

if [ ! -d "$ROOT_DIR/web/dist" ]; then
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

"$ROOT_DIR/bin/server" &
PIDS+=("$!")

node "$ROOT_DIR/web/serve.mjs" &
PIDS+=("$!")

# Keep running until one of the processes exits or start.sh is killed.
wait
