#!/usr/bin/env bash
# Starts the Kitebase support backend (Go) and web chat (React) until killed.
#
# Env: PORT, WEB_PORT, BACKEND_URL, ORDERS_API_URL. Stream and OpenAI credentials come
# from .env. The agent runs on Stream Agents' hosted router; the backend syncs
# agents/kitebase-support-stream3 to it at start and serves get_order_status itself.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ -f .env ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*# || ! "$line" =~ = ]] && continue
    key="${line%%=*}"
    key="${key// /}"
    # The suite's own settings win over .env.
    [[ -n "${!key+x}" ]] && continue
    export "$key=${line#*=}"
  done < .env
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-5173}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export AGENT_DIR="$ROOT/agents/kitebase-support-stream3"

# Build what is missing or out of date.
BACKEND_BIN="$ROOT/backend/bin/backend"
if [[ ! -x "$BACKEND_BIN" ]] || [[ -n "$(find "$ROOT/backend" -name '*.go' -newer "$BACKEND_BIN" -o -name go.mod -newer "$BACKEND_BIN")" ]]; then
  (cd "$ROOT/backend" && go build -o bin/backend .)
fi
if [[ ! -f "$ROOT/web/dist/index.html" ]] || [[ -n "$(find "$ROOT/web/src" "$ROOT/web/index.html" -newer "$ROOT/web/dist/index.html")" ]]; then
  (cd "$ROOT/web" && { [[ -d node_modules ]] || npm ci; } && npm run build)
fi

pids=()
cleanup() {
  trap - EXIT INT TERM
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

"$BACKEND_BIN" &
pids+=($!)
node "$ROOT/web/server.mjs" &
pids+=($!)

# Exit (and stop the other) if either one dies.
while :; do
  for pid in "${pids[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "start.sh: process $pid exited" >&2
      exit 1
    fi
  done
  sleep 1
done
