#!/usr/bin/env bash
# Starts the eve agent server, the Go backend (PORT) and the web app (WEB_PORT).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

if [[ -f .env ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    [[ -z "${!key:-}" ]] && export "$key=$value"
  done < .env
fi

: "${PORT:=8080}"
: "${WEB_PORT:=5173}"
: "${BACKEND_URL:=http://localhost:$PORT}"
: "${ORDERS_API_URL:=http://127.0.0.1:8090}"
export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

[[ -d node_modules ]] || npm ci --no-audit --no-fund
npx eve build >/dev/null
[[ -d web/node_modules ]] || (cd web && npm ci --no-audit --no-fund)
[[ -f web/dist/index.html ]] || (cd web && npm run build)
mkdir -p .bin
(cd backend && go build -o "$ROOT/.bin/backend" .)

EVE_PORT="${EVE_PORT:-$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')}"
EVE_BACKEND_USER="backend"
EVE_BACKEND_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_hex(24))')"
export EVE_BACKEND_USER EVE_BACKEND_PASSWORD

pids=()
cleanup() {
  trap - EXIT INT TERM
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

PORT="$EVE_PORT" node node_modules/eve/bin/eve.js start --host 127.0.0.1 --port "$EVE_PORT" &
pids+=($!)

EVE_URL="http://127.0.0.1:$EVE_PORT" WEB_DIR="$ROOT/web/dist" "$ROOT/.bin/backend" &
pids+=($!)

while true; do
  for pid in "${pids[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "process $pid exited; stopping" >&2
      exit 1
    fi
  done
  sleep 1
done
