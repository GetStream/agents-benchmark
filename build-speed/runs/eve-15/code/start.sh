#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY (and any missing defaults) from .env without overriding caller env vars
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if [[ "$line" == *=* ]]; then
      key="${line%%=*}"
      val="${line#*=}"
      val="${val%\"}"
      val="${val#\"}"
      val="${val%\'}"
      val="${val#\'}"
      if [[ -z "${!key:-}" ]]; then
        export "$key=$val"
      fi
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-21353}"
WEB_PORT="${WEB_PORT:-21354}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

EVE_PORT="$(node -e 'const net = require("node:net"); const s = net.createServer(); s.listen(0, "127.0.0.1", () => { console.log(s.address().port); s.close(); });')"
export EVE_URL="http://127.0.0.1:${EVE_PORT}"
export KNOWLEDGE_INDEX_PATH="$ROOT_DIR/eve-agent/data/knowledge-index.json"

PIDS=()
cleanup() {
  local code=$?
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  exit "$code"
}
trap cleanup INT TERM EXIT

# Ensure Go backend binary exists
if [[ ! -x "$ROOT_DIR/backend/server" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o server .)
fi

# 1. Start Vercel eve agent server on internal localhost port
(
  cd "$ROOT_DIR/eve-agent"
  exec ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
PIDS+=($!)

# 2. Start Go backend on $PORT
(
  cd "$ROOT_DIR/backend"
  exec ./server
) &
PIDS+=($!)

# 3. Start React web app static server on $WEB_PORT
(
  cd "$ROOT_DIR/web"
  exec node serve.mjs
) &
PIDS+=($!)

# Keep running until killed or any child exits
while true; do
  for pid in "${PIDS[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" || true
      exit 1
    fi
  done
  sleep 1
done
