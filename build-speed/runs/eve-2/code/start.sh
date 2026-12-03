#!/usr/bin/env bash
# Starts the eve agent server, the Go backend (PORT) and the web chat (WEB_PORT).
# Runs until killed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ -f "$ROOT/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    if [[ -z "${!key:-}" ]]; then export "$key=$value"; fi
  done < "$ROOT/.env"
fi

: "${PORT:?PORT is required}"
: "${WEB_PORT:?WEB_PORT is required}"
: "${ORDERS_API_URL:?ORDERS_API_URL is required}"
export BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"

free_port() {
  node -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})'
}

EVE_PORT="${EVE_PORT:-$(free_port)}"
EVE_BACKEND_SECRET="$(node -e 'console.log(require("crypto").randomBytes(24).toString("hex"))')"
export EVE_BACKEND_SECRET

log() { echo "[start] $*"; }

# Agent (eve)
cp "$ROOT"/knowledge/*.md "$ROOT/eve-agent/knowledge/"
if [[ ! -d "$ROOT/eve-agent/node_modules" ]]; then
  log "installing agent dependencies"
  (cd "$ROOT/eve-agent" && npm ci --no-audit --no-fund)
fi
log "building agent"
(cd "$ROOT/eve-agent" && npx eve build >/dev/null)

# Web
if [[ ! -d "$ROOT/web/node_modules" ]]; then
  log "installing web dependencies"
  (cd "$ROOT/web" && npm ci --no-audit --no-fund)
fi
if [[ ! -f "$ROOT/web/dist/index.html" ]]; then
  log "building web app"
  (cd "$ROOT/web" && npm run build >/dev/null)
fi

# Backend
log "building backend"
(cd "$ROOT/backend" && go build -o bin/backend .)

PIDS=()
cleanup() {
  trap - EXIT INT TERM
  for pid in "${PIDS[@]:-}"; do
    [[ -n "$pid" ]] || continue
    kill "$pid" 2>/dev/null || true
  done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

log "starting eve agent on 127.0.0.1:$EVE_PORT"
(cd "$ROOT/eve-agent" && PORT="$EVE_PORT" exec node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT") &
PIDS+=($!)

for _ in $(seq 1 120); do
  if curl -fsS "http://127.0.0.1:$EVE_PORT/eve/v1/health" >/dev/null 2>&1; then break; fi
  sleep 0.5
done

log "starting backend on :$PORT and web app on :$WEB_PORT"
EVE_URL="http://127.0.0.1:$EVE_PORT" "$ROOT/backend/bin/backend" -web-dir "$ROOT/web/dist" &
PIDS+=($!)

while true; do
  for pid in "${PIDS[@]}"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      log "process $pid exited; shutting down"
      exit 1
    fi
  done
  sleep 1
done
