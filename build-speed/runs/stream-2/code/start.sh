#!/usr/bin/env bash
# Starts the Go backend (the Stream Agents support agent) and the web app, and runs until killed.
# Expects PORT, WEB_PORT, BACKEND_URL and ORDERS_API_URL in the environment.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"
if ! command -v node >/dev/null 2>&1; then
  for candidate in "$HOME"/.nvm/versions/node/*/bin /Users/*/.nvm/versions/node/*/bin; do
    [ -x "$candidate/node" ] && export PATH="$PATH:$candidate" && break
  done
fi

# Stream and OpenAI credentials; whatever the caller already set wins.
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    [ -z "${!key:-}" ] && export "$key=$value"
  done < "$ROOT/.env"
fi

: "${PORT:=8080}"
: "${WEB_PORT:=5173}"
: "${BACKEND_URL:=http://localhost:$PORT}"
: "${ORDERS_API_URL:=http://127.0.0.1:8090}"
export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

mkdir -p "$ROOT/.bin"
(cd "$ROOT/backend" && go build -o "$ROOT/.bin/backend" .)

if [ ! -f "$ROOT/web/dist/index.html" ]; then
  (cd "$ROOT/web" && { [ -d node_modules ] || npm install --no-audit --no-fund; } && npm run build)
fi

pids=()
cleanup() {
  trap - INT TERM EXIT
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup INT TERM EXIT

AGENT_DIR="$ROOT/agents/kitebase-support" "$ROOT/.bin/backend" &
pids+=($!)
node "$ROOT/web/server.mjs" &
pids+=($!)

# Exit (and stop the other) if either process dies.
while true; do
  for pid in "${pids[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "process $pid exited" >&2
      exit 1
    fi
  done
  sleep 2
done
