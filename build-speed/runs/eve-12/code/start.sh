#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load .env without overwriting variables already provided by the caller
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

# Pick an unused local port for the internal eve agent runtime
EVE_PORT="$(node -e '
const net = require("node:net");
const srv = net.createServer();
srv.listen(0, "127.0.0.1", () => {
  console.log(srv.address().port);
  srv.close();
});
')"

PIDS=()

cleanup() {
  local code=$?
  trap - SIGTERM SIGINT EXIT
  for pid in "${PIDS[@]:-}"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  exit "$code"
}
trap cleanup SIGTERM SIGINT EXIT

# 1. Start eve agent runtime directly from built Nitro output
rm -rf "$ROOT_DIR/eve-agent/.eve/.workflow-data"
(
  cd "$ROOT_DIR/eve-agent"
  exec env \
    PORT="$EVE_PORT" \
    HOST="127.0.0.1" \
    WORKFLOW_LOCAL_BASE_URL="http://127.0.0.1:$EVE_PORT" \
    EVE_SCHEDULES_DISABLED="1" \
    OPENAI_API_KEY="${OPENAI_API_KEY:-}" \
    ORDERS_API_URL="$ORDERS_API_URL" \
    node .output/server/index.mjs
) &
PIDS+=("$!")

# 2. Start Go backend
(
  cd "$ROOT_DIR/backend"
  exec env \
    PORT="$PORT" \
    EVE_URL="http://127.0.0.1:$EVE_PORT" \
    ./server
) &
PIDS+=("$!")

# 3. Start React web app static server
(
  cd "$ROOT_DIR/web"
  exec env \
    WEB_PORT="$WEB_PORT" \
    BACKEND_URL="$BACKEND_URL" \
    node serve.mjs
) &
PIDS+=("$!")

# Wait until any child exits or we receive a signal
wait
