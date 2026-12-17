#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Preserve caller-provided runtime variables before loading .env
_PORT="${PORT:-8080}"
_WEB_PORT="${WEB_PORT:-3000}"
_BACKEND_URL="${BACKEND_URL:-http://localhost:${_PORT}}"
_ORDERS_API_URL="${ORDERS_API_URL:-}"

if [[ -f "${ROOT_DIR}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/.env"
  set +a
fi

export PORT="${_PORT}"
export WEB_PORT="${_WEB_PORT}"
export BACKEND_URL="${_BACKEND_URL}"
export ORDERS_API_URL="${_ORDERS_API_URL}"

# Build Go backend if binary is missing
if [[ ! -x "${ROOT_DIR}/bin/kitebase-backend" ]]; then
  (cd "${ROOT_DIR}/backend" && go build -o "${ROOT_DIR}/bin/kitebase-backend" .)
fi

# Build React web app if dist is missing
if [[ ! -d "${ROOT_DIR}/web/dist" ]]; then
  (cd "${ROOT_DIR}/web" && npm run build)
fi

"${ROOT_DIR}/bin/kitebase-backend" &
BACKEND_PID=$!

node "${ROOT_DIR}/web/server.mjs" &
WEB_PID=$!

cleanup() {
  kill "${BACKEND_PID}" "${WEB_PID}" 2>/dev/null || true
  wait "${BACKEND_PID}" "${WEB_PID}" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# Keep running until killed or either process exits
while kill -0 "${BACKEND_PID}" 2>/dev/null && kill -0 "${WEB_PID}" 2>/dev/null; do
  sleep 1
done
