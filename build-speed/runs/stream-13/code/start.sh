#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load .env without overriding variables already supplied by the caller.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    if [[ -z "${!key+x}" ]]; then
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-21133}"
export WEB_PORT="${WEB_PORT:-21135}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export AGENT_NAME="${AGENT_NAME:-kitebase-support-s13}"

# Ensure node and go are on PATH even in non-interactive shells.
for dir in /opt/homebrew/bin /usr/local/bin "$HOME/.nvm/versions/node"/*/bin; do
  if [[ -d "$dir" && ":$PATH:" != *":$dir:"* ]]; then
    PATH="$dir:$PATH"
  fi
done
export PATH

if [[ ! -x "$ROOT_DIR/backend/kitebase-backend" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o kitebase-backend .)
fi

if [[ ! -f "$ROOT_DIR/web/dist/index.html" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

BACKEND_PID=""
WEB_PID=""

cleanup() {
  trap - INT TERM EXIT
  if [[ -n "$WEB_PID" ]]; then
    kill "$WEB_PID" 2>/dev/null || true
  fi
  if [[ -n "$BACKEND_PID" ]]; then
    kill "$BACKEND_PID" 2>/dev/null || true
  fi
  wait "$WEB_PID" "$BACKEND_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

"$ROOT_DIR/backend/kitebase-backend" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until killed or either process exits.
while kill -0 "$BACKEND_PID" 2>/dev/null && kill -0 "$WEB_PID" 2>/dev/null; do
  sleep 0.5
done

wait "$BACKEND_PID" "$WEB_PID" 2>/dev/null || true
