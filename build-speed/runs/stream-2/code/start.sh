#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load defaults from .env without overriding env vars already provided by caller.
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* || "$line" != *=* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    if [[ -z "${!key+x}" ]]; then
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-21023}"
export WEB_PORT="${WEB_PORT:-21025}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export AGENT_DIR="${AGENT_DIR:-$ROOT_DIR/agents/kitebase-support}"

if [[ ! -x "$ROOT_DIR/bin/kitebase-backend" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o "$ROOT_DIR/bin/kitebase-backend" .)
fi

if [[ ! -f "$ROOT_DIR/web/dist/index.html" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

BACKEND_PID=""
WEB_PID=""

cleanup() {
  local code=$?
  trap - EXIT INT TERM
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

"$ROOT_DIR/bin/kitebase-backend" &
BACKEND_PID=$!

node "$ROOT_DIR/web/server.mjs" &
WEB_PID=$!

# Keep running until killed or a child process exits.
while kill -0 "$BACKEND_PID" 2>/dev/null && kill -0 "$WEB_PID" 2>/dev/null; do
  sleep 1
done
