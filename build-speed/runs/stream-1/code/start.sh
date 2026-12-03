#!/usr/bin/env bash
# Starts the Kitebase support backend (Go) and web app (React) until killed.
# Env: PORT, WEB_PORT, BACKEND_URL, ORDERS_API_URL.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# Credentials (STREAM_API_KEY, STREAM_API_SECRET, OPENAI_API_KEY) without overriding the caller's env.
if [[ -f .env ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    [[ -z "${!key:-}" ]] && export "$key=$value"
  done < .env
fi

export PORT="${PORT:-8080}"
export WEB_PORT="${WEB_PORT:-5173}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
export ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"
export DO_NOT_TRACK=1

export GOPATH="$ROOT/.gopath" GOCACHE="$ROOT/.gocache" npm_config_cache="$ROOT/.npm-cache"

if [[ ! -x bin/kitebase-backend || -n "$(find backend -newer bin/kitebase-backend -name '*.go' -o -newer bin/kitebase-backend -name 'go.mod' 2>/dev/null)" ]]; then
  (cd backend && go build -o ../bin/kitebase-backend .)
fi
if [[ ! -d web/node_modules ]]; then
  (cd web && npm install --no-audit --no-fund)
fi
if [[ ! -f web/dist/index.html ]]; then
  (cd web && npm run build)
fi

pids=()
cleanup() {
  trap - EXIT INT TERM
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

bin/kitebase-backend &
pids+=($!)
node web/server.mjs &
pids+=($!)

# Exit (and take the other down) if either process dies.
while true; do
  for pid in "${pids[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "process $pid exited" >&2
      exit 1
    fi
  done
  sleep 1
done
