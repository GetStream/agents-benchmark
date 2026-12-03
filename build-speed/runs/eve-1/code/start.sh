#!/usr/bin/env bash
# Starts the eve agent server, the Go backend and the web app; runs until killed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

: "${PORT:=8080}"
: "${WEB_PORT:=5173}"
: "${BACKEND_URL:=http://localhost:$PORT}"
: "${ORDERS_API_URL:=http://127.0.0.1:8090}"
export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

pids=()
tree_pids() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do tree_pids "$child"; done
  echo "$1"
}
cleanup() {
  trap - EXIT INT TERM
  local all=()
  for pid in ${pids[@]+"${pids[@]}"}; do all+=($(tree_pids "$pid")); done
  [[ ${#all[@]} -gt 0 ]] || return 0
  kill "${all[@]}" 2>/dev/null || true
  local alive
  for _ in 1 2 3 4 5; do
    alive=0
    for pid in "${all[@]}"; do kill -0 "$pid" 2>/dev/null && alive=1; done
    [[ $alive -eq 1 ]] || return 0
    sleep 1
  done
  kill -9 "${all[@]}" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

free_port() {
  node -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})'
}

echo "[start] building agent"
(
  cd agent-svc
  [[ -d node_modules ]] || npm ci --no-audit --no-fund
  node scripts/sync-content.mjs
  ./node_modules/.bin/eve build > /dev/null
)

echo "[start] building backend"
(cd backend && go build -o "$ROOT/.bin/backend" .)

echo "[start] building web"
(
  cd web
  [[ -d node_modules ]] || npm ci --no-audit --no-fund
  npx vite build --logLevel warn
)

EVE_PORT="${EVE_PORT:-$(free_port)}"
echo "[start] eve agent server on 127.0.0.1:$EVE_PORT"
(cd agent-svc && PORT="$EVE_PORT" exec ./node_modules/.bin/eve start --host 127.0.0.1) &
pids+=($!)

echo "[start] backend on :$PORT, web on :$WEB_PORT"
EVE_URL="http://127.0.0.1:$EVE_PORT" WEB_DIR="$ROOT/web/dist" "$ROOT/.bin/backend" &
pids+=($!)

while true; do
  for pid in "${pids[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "[start] process $pid exited; shutting down"
      exit 1
    fi
  done
  sleep 2
done
