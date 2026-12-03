#!/usr/bin/env bash
# Starts the LangChain agent service, the Go backend and the web app.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"

set -a
# shellcheck disable=SC1091
. "$ROOT/.env"
set +a

: "${PORT:=8080}"
: "${WEB_PORT:=5173}"
: "${BACKEND_URL:=http://localhost:$PORT}"
: "${ORDERS_API_URL:=http://127.0.0.1:8090}"
export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

if [ ! -x "$ROOT/.venv/bin/python" ]; then
  python3 -m venv "$ROOT/.venv"
  "$ROOT/.venv/bin/pip" install -q -r "$ROOT/agent/requirements.txt"
fi
(cd "$ROOT/backend" && go build -o "$ROOT/bin/backend" .)
if [ ! -f "$ROOT/web/dist/index.html" ]; then
  (cd "$ROOT/web" && { [ -d node_modules ] || npm install; } && npm run build)
fi

SOCK_DIR="$(mktemp -d /tmp/kitebase-agent.XXXXXX)"
export AGENT_SOCKET="$SOCK_DIR/agent.sock"

PIDS=""
cleanup() {
  for pid in $PIDS; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
  rm -rf "$SOCK_DIR"
}
trap cleanup EXIT
trap 'exit 0' INT TERM

"$ROOT/.venv/bin/uvicorn" --app-dir "$ROOT/agent" --uds "$AGENT_SOCKET" --workers 1 --log-level warning agent:app &
PIDS="$PIDS $!"

WEB_DIR="$ROOT/web/dist" "$ROOT/bin/backend" &
PIDS="$PIDS $!"

while true; do
  for pid in $PIDS; do
    kill -0 "$pid" 2>/dev/null || { echo "process $pid exited" >&2; exit 1; }
  done
  sleep 1
done
