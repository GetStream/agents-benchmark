#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY from .env if not already provided in the environment
if [[ -z "${OPENAI_API_KEY:-}" && -f "$ROOT_DIR/.env" ]]; then
  OPENAI_API_KEY="$(grep -E '^OPENAI_API_KEY=' "$ROOT_DIR/.env" | head -n1 | cut -d'=' -f2-)"
  export OPENAI_API_KEY
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

if [[ -z "${EVE_PORT:-}" ]]; then
  EVE_PORT="$(node -e 'const net = require("node:net"); const s = net.createServer(); s.listen(0, "127.0.0.1", () => { console.log(s.address().port); s.close(); });')"
fi

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL EVE_PORT

PIDS=()
cleanup() {
  for pid in "${PIDS[@]:-}"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 1. Start Vercel eve 1.0 agent server (fresh workflow-data per run)
rm -rf "$ROOT_DIR/eve-agent/.eve/.workflow-data"
(
  cd "$ROOT_DIR/eve-agent"
  exec env \
    PORT="$EVE_PORT" \
    OPENAI_API_KEY="${OPENAI_API_KEY:-}" \
    ORDERS_API_URL="$ORDERS_API_URL" \
    KNOWLEDGE_INDEX_PATH="$ROOT_DIR/eve-agent/data/knowledge-index.json" \
    WORKFLOW_LOCAL_BASE_URL="http://127.0.0.1:${EVE_PORT}" \
    ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT"
) &
PIDS+=($!)

# 2. Start Go backend (exposes /health and /chat on $PORT)
EVE_URL="http://127.0.0.1:${EVE_PORT}" \
  PORT="$PORT" \
  "$ROOT_DIR/bin/kitebase-backend" &
PIDS+=($!)

# 3. Start static web server for built React app on $WEB_PORT
WEB_PORT="$WEB_PORT" \
  BACKEND_URL="$BACKEND_URL" \
  WEB_DIST_DIR="$ROOT_DIR/web/dist" \
  "$ROOT_DIR/bin/kitebase-web" &
PIDS+=($!)

wait
