#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load .env without overwriting variables provided by the caller
if [[ -f "$ROOT_DIR/.env" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$val"
    fi
  done < "$ROOT_DIR/.env"
fi

PORT="${PORT:-21333}"
WEB_PORT="${WEB_PORT:-21334}"
BACKEND_URL="${BACKEND_URL:-http://localhost:$PORT}"
ORDERS_API_URL="${ORDERS_API_URL:-http://127.0.0.1:21336}"

# Pick an available internal port for the eve agent server
if [[ -z "${EVE_PORT:-}" ]]; then
  EVE_PORT="$(node -e '
    const net = require("node:net");
    const first = Number(process.env.DEV_PORT_FIRST || 21333);
    const last = Number(process.env.DEV_PORT_LAST || 21339);
    const avoid = new Set([
      Number(process.env.PORT || 0),
      Number(process.env.WEB_PORT || 0),
    ]);
    try {
      const u = new URL(process.env.ORDERS_API_URL || "");
      if (u.port) avoid.add(Number(u.port));
    } catch {}

    function canBind(port) {
      return new Promise((resolve) => {
        const srv = net.createServer();
        srv.unref();
        srv.once("error", () => resolve(false));
        srv.listen(port, "127.0.0.1", () => {
          const addr = srv.address();
          const chosen = typeof addr === "object" && addr ? addr.port : port;
          srv.close(() => resolve(chosen));
        });
      });
    }

    (async () => {
      for (let p = last; p >= first; p--) {
        if (avoid.has(p)) continue;
        const ok = await canBind(p);
        if (ok) { console.log(ok); return; }
      }
      const fallback = await canBind(0);
      console.log(fallback);
    })();
  ')"
fi

PIDS=()

cleanup() {
  trap - INT TERM EXIT
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
}
trap cleanup INT TERM EXIT

# 1. Start Vercel eve agent server (self-hosted production build)
(
  cd "$ROOT_DIR/eve-agent"
  exec env \
    PORT="$EVE_PORT" \
    HOST="127.0.0.1" \
    WORKFLOW_LOCAL_BASE_URL="http://127.0.0.1:$EVE_PORT" \
    EVE_SCHEDULES_DISABLED="1" \
    ORDERS_API_URL="$ORDERS_API_URL" \
    OPENAI_API_KEY="${OPENAI_API_KEY:-}" \
    KNOWLEDGE_INDEX_PATH="$ROOT_DIR/eve-agent/data/knowledge-index.json" \
    ./node_modules/.bin/eve start --host 127.0.0.1 --port "$EVE_PORT" --no-schedules
) &
PIDS+=($!)

# 2. Start Go backend
env \
  PORT="$PORT" \
  EVE_URL="http://127.0.0.1:$EVE_PORT" \
  "$ROOT_DIR/backend/server" &
PIDS+=($!)

# 3. Start React web app server
env \
  WEB_PORT="$WEB_PORT" \
  BACKEND_URL="$BACKEND_URL" \
  node "$ROOT_DIR/web/server.mjs" &
PIDS+=($!)

# Keep running until killed or a child exits
wait
