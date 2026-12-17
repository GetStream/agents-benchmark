#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Load .env defaults without overriding environment variables already set by the caller
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue
    key="$(echo "$key" | xargs)"
    if [[ -z "${!key+x}" ]]; then
      export "$key=$value"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-8080}"
WEB_PORT="${WEB_PORT:-3000}"
BACKEND_URL="${BACKEND_URL:-http://localhost:${PORT}}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:8090}"

export PORT WEB_PORT BACKEND_URL ORDERS_API_URL

TMP_RUN_DIR="$(mktemp -d)"
AGENT_PORT_FILE="$TMP_RUN_DIR/agent.port"

AGENT_PID=""
BACKEND_PID=""
WEB_PID=""

cleanup() {
  for pid in "$WEB_PID" "$BACKEND_PID" "$AGENT_PID"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  rm -rf "$TMP_RUN_DIR"
}
trap cleanup EXIT INT TERM

# Ensure Go binaries are built
if [[ ! -x "$ROOT_DIR/backend/bin/kitebase-backend" ]] || [[ ! -x "$ROOT_DIR/backend/bin/kitebase-webserve" ]]; then
  (cd "$ROOT_DIR/backend" && mkdir -p bin && go build -o bin/kitebase-backend . && go build -o bin/kitebase-webserve ./cmd/webserve)
fi

# 1. Start LangChain agent service on an OS-assigned free localhost port
"$ROOT_DIR/agent/.venv/bin/python" "$ROOT_DIR/agent/server.py" \
  --host 127.0.0.1 \
  --port 0 \
  --port-file "$AGENT_PORT_FILE" &
AGENT_PID=$!

# Wait for agent port file
for _ in $(seq 1 100); do
  if [[ -s "$AGENT_PORT_FILE" ]]; then
    break
  fi
  if ! kill -0 "$AGENT_PID" 2>/dev/null; then
    echo "[start.sh] LangChain agent exited prematurely" >&2
    exit 1
  fi
  sleep 0.1
done

if [[ ! -s "$AGENT_PORT_FILE" ]]; then
  echo "[start.sh] Timed out waiting for LangChain agent port" >&2
  exit 1
fi

AGENT_PORT="$(cat "$AGENT_PORT_FILE")"
export AGENT_URL="http://127.0.0.1:${AGENT_PORT}"

# 2. Start Go backend on $PORT
"$ROOT_DIR/backend/bin/kitebase-backend" &
BACKEND_PID=$!

# 3. Start static web server on $WEB_PORT serving prebuilt React app with runtime BACKEND_URL
WEB_DIST_DIR="$ROOT_DIR/web/dist" "$ROOT_DIR/backend/bin/kitebase-webserve" &
WEB_PID=$!

# Keep running until killed or a child process exits
wait "$BACKEND_PID" "$WEB_PID" "$AGENT_PID"
