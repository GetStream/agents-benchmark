#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load OPENAI_API_KEY from .env without overriding caller-provided environment variables
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-3000}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

AGENT_SOCKET="/tmp/kb-agent-${PORT}-$$.sock"
rm -f "$AGENT_SOCKET"

# Ensure binaries/bundles exist
if [[ ! -x "$ROOT_DIR/backend/server" ]]; then
  (cd "$ROOT_DIR/backend" && go build -o server .)
fi

if [[ ! -f "$ROOT_DIR/web/dist/index.html" ]]; then
  (cd "$ROOT_DIR/web" && npm run build)
fi

PIDS=()
cleanup() {
  for pid in "${PIDS[@]:-}"; do
    kill "$pid" 2>/dev/null || true
  done
  wait 2>/dev/null || true
  rm -f "$AGENT_SOCKET"
}
trap cleanup EXIT INT TERM

"$ROOT_DIR/agent/.venv/bin/uvicorn" server:app \
  --app-dir "$ROOT_DIR/agent" \
  --uds "$AGENT_SOCKET" \
  --log-level info &
PIDS+=($!)

AGENT_SOCKET="$AGENT_SOCKET" "$ROOT_DIR/backend/server" &
PIDS+=($!)

node "$ROOT_DIR/web/serve.mjs" &
PIDS+=($!)

wait
