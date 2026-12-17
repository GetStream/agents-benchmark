#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load credentials from .env without overriding env vars passed by the caller.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    val="${val%\"}"
    val="${val#\"}"
    val="${val%\'}"
    val="${val#\'}"
    if [[ -n "$key" && -z "${!key:-}" ]]; then
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export AGENT_NAME="${AGENT_NAME:-kitebase-support-s12}"

if [[ ! -x "$ROOT_DIR/backend/kitebase-server" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o kitebase-server .)
fi

if [[ ! -d "$ROOT_DIR/web/dist" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

"$ROOT_DIR/backend/kitebase-server" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

cleanup() {
  kill "$BACKEND_PID" "$WEB_PID" 2>/dev/null || true
  wait "$BACKEND_PID" "$WEB_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

wait "$BACKEND_PID" "$WEB_PID"
