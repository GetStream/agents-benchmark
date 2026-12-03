#!/usr/bin/env bash
# Starts the Kitebase support backend (Go, on $PORT) and serves the web app (on $WEB_PORT).
# Runs until killed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# Stream and OpenAI credentials; variables already set by the caller win.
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
export AGENT_DIR="$ROOT/agents/kitebase-stream0"
export WEB_DIR="$ROOT/web/dist"

# Build the backend; keep the last good binary if the build can't run here.
if (cd backend && go build -o bin/backend .) ; then
  echo "backend built"
elif [[ -x backend/bin/backend ]]; then
  echo "backend build failed, using the existing binary" >&2
else
  echo "backend build failed" >&2
  exit 1
fi

# Build the web app; keep the last good build if it can't run here.
if [[ ! -d web/node_modules ]]; then
  (cd web && npm install --no-audit --no-fund) || true
fi
(cd web && npm run build) || [[ -f web/dist/index.html ]]

cd backend
exec ./bin/backend
