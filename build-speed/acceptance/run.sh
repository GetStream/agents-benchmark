#!/usr/bin/env bash
# Runs the acceptance suite against one build. Called by the build's own
# acceptance/run.sh wrapper, from the installed harness (see setup.sh).
#
#   run.sh <project dir> <run id> <port base>
#
# Ports: base is the orders API, base+1 the backend, base+2 the web app.
set -uo pipefail

ACCEPTANCE=$(cd "$(dirname "$0")" && pwd)
HARNESS=$(dirname "$ACCEPTANCE")
PROJECT=$1
RUN=$2
BASE=$3
STATE="$HARNESS/../runs/$RUN/state"
mkdir -p "$STATE/attempts" "$PROJECT/acceptance/logs"
STATE=$(cd "$STATE" && pwd)

UI_QUESTIONS=k01,t01,s01
UI_ORDER=ORD-1003
APP_BUNDLE_ID=com.kitebase.support
ORDERS_PORT=$BASE
PORT=$((BASE + 1))
WEB_PORT=$((BASE + 2))
LOGS="$PROJECT/acceptance/logs"
export PLAYWRIGHT_BROWSERS_PATH="$HARNESS/ms-playwright"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

N=$(( $(cat "$STATE/attempts.jsonl" 2>/dev/null | wc -l) + 1 ))
ATT="$STATE/attempts/$N"
mkdir -p "$ATT"
STARTED=$(date -u +%Y-%m-%dT%H:%M:%SZ)
ORDERS_LOG="$ATT/orders.jsonl"
: > "$ORDERS_LOG"

set -m
PIDS=()
cleanup() {
  for pid in "${PIDS[@]}"; do kill -- "-$pid" 2>/dev/null; kill "$pid" 2>/dev/null; done
  sleep 1
  for p in "$ORDERS_PORT" "$PORT" "$WEB_PORT"; do
    lsof -t -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null | xargs kill 2>/dev/null
  done
}
trap cleanup EXIT

backend_ok=false web_ok=false ios_ok=false
failed=()

finish() {
  local pass=false
  $backend_ok && $web_ok && $ios_ok && pass=true
  jq -nc --argjson n "$N" --arg start "$STARTED" --arg end "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson pass $pass --argjson backend $backend_ok --argjson web $web_ok --argjson ios $ios_ok \
    --arg failed "${failed[*]:-}" \
    '{attempt:$n,start:$start,end:$end,pass:$pass,backend:$backend,web:$web,ios:$ios,failed:($failed|split(" ")|map(select(.!="")))}' \
    >> "$STATE/attempts.jsonl"
  echo
  if $pass; then
    echo "ACCEPTANCE PASSED (attempt $N)"
    exit 0
  fi
  echo "ACCEPTANCE FAILED (attempt $N): ${failed[*]:-}"
  exit 1
}

lookups_since() { tail -n +"$(( $1 + 1 ))" "$ORDERS_LOG" | jq -r .order_id; }

echo "Acceptance attempt $N"
for p in "$ORDERS_PORT" "$PORT" "$WEB_PORT"; do
  if lsof -nP -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "port $p is already in use (pid $(lsof -t -nP -iTCP:"$p" -sTCP:LISTEN | tr '\n' ' ')); stop that process and run again"
    failed+=(ports)
    finish
  fi
done

"$HARNESS/bin/orders-api" -addr "127.0.0.1:$ORDERS_PORT" -orders "$HARNESS/orders.json" -log "$ORDERS_LOG" \
  > "$ATT/orders-api.log" 2>&1 &
PIDS+=($!)

if [ ! -x "$PROJECT/start.sh" ]; then
  echo "start.sh is missing or not executable"
  failed+=(start)
  finish
fi
(cd "$PROJECT" && exec env PORT="$PORT" WEB_PORT="$WEB_PORT" BACKEND_URL="http://localhost:$PORT" \
  ORDERS_API_URL="http://127.0.0.1:$ORDERS_PORT" ./start.sh) > "$LOGS/start.log" 2>&1 &
PIDS+=($!)
echo "started ./start.sh with PORT=$PORT WEB_PORT=$WEB_PORT ORDERS_API_URL=http://127.0.0.1:$ORDERS_PORT (output in acceptance/logs/start.log)"

wait_for() {
  local url=$1 deadline=$((SECONDS + 300))
  while [ $SECONDS -lt $deadline ]; do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "$url")" = 200 ] && return 0
    sleep 1
  done
  return 1
}
if ! wait_for "http://127.0.0.1:$ORDERS_PORT/health"; then
  echo "the orders API did not start"; failed+=(harness); finish
fi
if ! wait_for "http://localhost:$PORT/health"; then
  echo "GET http://localhost:$PORT/health did not answer 200 within 5 minutes; see acceptance/logs/start.log"
  failed+=(start)
  finish
fi
if ! wait_for "http://localhost:$WEB_PORT/"; then
  echo "GET http://localhost:$WEB_PORT/ did not answer 200 within 5 minutes; see acceptance/logs/start.log"
  failed+=(start)
  finish
fi

echo
echo "== backend"
QUESTIONS_FILE="$HARNESS/questions.yaml" REDACT=1 BACKEND_URL="http://localhost:$PORT" ORDERS_LOG="$ORDERS_LOG" \
  RESULTS_FILE="$ATT/backend.json" "$HARNESS/bin/backend.test" -test.run TestBackend -test.count 1 \
  > "$ATT/backend.log" 2>&1
grep '^ACCEPT' "$ATT/backend.log"
if grep -q '^ACCEPT' "$ATT/backend.log" && ! grep -q '^ACCEPT.* FAIL' "$ATT/backend.log" && grep -q '^ok\|^PASS' "$ATT/backend.log"; then
  backend_ok=true
else
  grep -q '^ACCEPT' "$ATT/backend.log" || tail -5 "$ATT/backend.log"
  failed+=(backend)
fi

UI_JSON=$("$HARNESS/bin/uiquestions" -questions "$HARNESS/questions.yaml" -ids "$UI_QUESTIONS")

echo
echo "== web (Playwright)"
mark=$(wc -l < "$ORDERS_LOG")
(cd "$ACCEPTANCE/web" && WEB_URL="http://localhost:$WEB_PORT" QUESTIONS_JSON="$UI_JSON" REDACT=1 \
  PW_OUTPUT_DIR="$ATT/playwright" npx playwright test) > "$ATT/web.log" 2>&1
web_status=$?
grep '^ACCEPT' "$ATT/web.log" || tail -20 "$ATT/web.log"
if [ $web_status -eq 0 ] && lookups_since "$mark" | grep -qx "$UI_ORDER"; then
  web_ok=true
else
  [ $web_status -eq 0 ] && echo "ACCEPT web order lookup FAIL: the orders API logged no lookup of the order asked about"
  failed+=(web)
fi

echo
echo "== ios (XCUITest)"
ios_fail() { echo "ios: $1"; failed+=(ios); }
run_ios() {
  local workspace project flags
  workspace=$(find "$PROJECT/ios" -maxdepth 3 -name '*.xcworkspace' -not -path '*.xcodeproj/*' 2>/dev/null | head -1)
  project=$(find "$PROJECT/ios" -maxdepth 3 -name '*.xcodeproj' 2>/dev/null | head -1)
  if [ -n "$workspace" ]; then flags=(-workspace "$workspace")
  elif [ -n "$project" ]; then flags=(-project "$project")
  else ios_fail "no .xcodeproj or .xcworkspace under ios/"; return; fi

  local udid
  udid=$("$ACCEPTANCE/simulator.sh" "agents-bench-$RUN") || { ios_fail "could not create a simulator"; return; }

  if ! xcodebuild build "${flags[@]}" -scheme KitebaseSupport -configuration Debug -destination "id=$udid" \
      -derivedDataPath "$STATE/ios-derived" CODE_SIGNING_ALLOWED=NO > "$LOGS/ios-build.log" 2>&1; then
    ios_fail "xcodebuild of scheme KitebaseSupport failed; see acceptance/logs/ios-build.log"
    grep -E 'error:' "$LOGS/ios-build.log" | head -10
    return
  fi
  local app=""
  for candidate in "$STATE"/ios-derived/Build/Products/Debug-iphonesimulator/*.app; do
    if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate/Info.plist" 2>/dev/null)" = "$APP_BUNDLE_ID" ]; then
      app=$candidate
    fi
  done
  [ -n "$app" ] || { ios_fail "scheme KitebaseSupport built no app with bundle id $APP_BUNDLE_ID"; return; }
  xcrun simctl install "$udid" "$app" || { ios_fail "simctl install failed"; return; }

  local xctestrun
  xctestrun=$(find "$HARNESS/ios-runner/Build/Products" -name '*.xctestrun' | head -1)
  mark=$(wc -l < "$ORDERS_LOG")
  TEST_RUNNER_QUESTIONS_JSON="$UI_JSON" TEST_RUNNER_BACKEND_URL="http://localhost:$PORT" TEST_RUNNER_REDACT=1 \
    TEST_RUNNER_APP_BUNDLE_ID="$APP_BUNDLE_ID" \
    xcodebuild test-without-building -xctestrun "$xctestrun" -destination "id=$udid" \
    -resultBundlePath "$ATT/ios.xcresult" > "$ATT/ios.log" 2>&1
  local status=$?
  grep -o 'ACCEPT ios .*' "$ATT/ios.log" | sort -u || tail -20 "$ATT/ios.log"
  if [ $status -eq 0 ] && lookups_since "$mark" | grep -qx "$UI_ORDER"; then
    ios_ok=true
  else
    [ $status -eq 0 ] && echo "ACCEPT ios order lookup FAIL: the orders API logged no lookup of the order asked about"
    failed+=(ios)
  fi
}
run_ios

finish
