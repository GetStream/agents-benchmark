#!/usr/bin/env bash
# Records the same three-question conversation (public/sample-questions.yaml)
# in the web and iOS apps of each framework's median run, then puts the three
# frameworks side by side with their build time on top, in videos/.
#
#   record.sh                         median run of each framework
#   RUNS="stream-2 langchain-1 eve-3" record.sh
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
H="$BENCH_ROOT/harness"
OUT="$HERE/videos"
WORK="$BENCH_ROOT/recordings"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export PLAYWRIGHT_BROWSERS_PATH="$H/ms-playwright"
mkdir -p "$OUT" "$WORK"

median_run() {
  jq -s -r --arg fw "$1" '
    map(select(.framework == $fw and .n > 0)) | sort_by(.build_minutes // 1e9)
    | if length == 0 then empty else .[(length - 1) / 2 | floor] | "\(.framework)-\(.n)" end' \
    "$HERE"/runs/*/timing.json
}
if [ -z "${RUNS:-}" ]; then
  RUNS="$(median_run stream) $(median_run langchain) $(median_run eve)"
fi

QUESTIONS=$("$H/bin/uiquestions" -questions "$HERE/public/sample-questions.yaml" -ids sample-knowledge,sample-tool,sample-skill)

declare -A NAME=([stream]="Stream Agents" [langchain]="LangChain" [eve]="Vercel eve")
web_inputs=() ios_inputs=()
for run in $RUNS; do
  dir="$BENCH_ROOT/runs/$run"
  fw=$(jq -r .framework "$dir/state/run.json")
  minutes=$(jq -r '.build_minutes // "did not pass"' "$HERE/runs/$run/timing.json" 2>/dev/null || echo "?")
  base=$(jq -r .port_base "$dir/state/run.json")
  w="$WORK/$run"
  rm -rf "$w" && mkdir -p "$w"
  caption="built in $minutes min"
  [ "$minutes" = "did not pass" ] && caption="did not pass in 3 h"

  "$H/bin/orders-api" -addr "127.0.0.1:$base" -orders "$H/orders.json" -log "$w/orders.jsonl" > /dev/null 2>&1 &
  orders=$!
  set -m
  (cd "$dir/project" && exec env PORT=$((base + 1)) WEB_PORT=$((base + 2)) BACKEND_URL="http://localhost:$((base + 1))" \
    ORDERS_API_URL="http://127.0.0.1:$base" ./start.sh) > "$w/start.log" 2>&1 &
  app=$!
  set +m
  until curl -sf -o /dev/null "http://localhost:$((base + 1))/health" && curl -sf -o /dev/null "http://localhost:$((base + 2))/"; do sleep 1; done

  (cd "$H/acceptance/web" && WEB_URL="http://localhost:$((base + 2))" QUESTIONS_JSON="$QUESTIONS" CONVERSATION=1 \
    RECORD_DIR="$w" PW_OUTPUT_DIR="$w/playwright" npx playwright test > "$w/web.log" 2>&1)
  (cd "$H/acceptance/web" && node label.mjs "$w/label.png" 540 "${NAME[$fw]}" "$caption")
  web_inputs+=("$w/web.webm|$w/label.png")

  if [ "${SKIP_IOS:-}" != 1 ]; then
    udid=$("$H/acceptance/simulator.sh" "agents-bench-$run")
    # A device with two screens (iPhone Duo) needs one named; the app is on the primary one.
    display=$(timeout --signal=INT 3 xcrun simctl io "$udid" recordVideo --codec=h264 --force "$w/probe.mp4" 2>&1 < /dev/null |
      sed -n 's/.*--display=\([0-9]*\) .*(primary) .*/\1/p' || true)
    rm -f "$w/probe.mp4"
    xcrun simctl io "$udid" recordVideo ${display:+--display="$display"} --codec=h264 --force "$w/ios.mp4" > "$w/record.log" 2>&1 &
    rec=$!
    sleep 2
    kill -0 "$rec" 2>/dev/null || { echo "recordVideo failed for $run: $(cat "$w/record.log")" >&2; exit 1; }
    TEST_RUNNER_QUESTIONS_JSON="$QUESTIONS" TEST_RUNNER_BACKEND_URL="http://localhost:$((base + 1))" TEST_RUNNER_CONVERSATION=1 \
      xcodebuild test-without-building -xctestrun "$(find "$H/ios-runner/Build/Products" -name '*.xctestrun' | head -1)" \
      -destination "id=$udid" > "$w/ios.log" 2>&1 || true
    kill -INT "$rec"; wait "$rec" || true
    ios_inputs+=("$w/ios.mp4|$w/label.png")
  fi

  kill -- "-$app" 2>/dev/null || true
  kill "$orders" 2>/dev/null || true
  for p in $((base + 1)) $((base + 2)); do lsof -t -nP -iTCP:$p -sTCP:LISTEN | xargs kill 2>/dev/null || true; done
done

duration() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1"; }

side_by_side() {
  local out=$1 height=$2; shift 2
  local args=() filters="" stack="" longest=0 i=0
  for pair in "$@"; do
    local d
    d=$(duration "${pair%%|*}")
    longest=$(echo "if ($d > $longest) $d else $longest" | bc)
  done
  for pair in "$@"; do
    args+=(-i "${pair%%|*}" -i "${pair##*|}")
    filters+="[$((2 * i)):v]fps=30,scale=540:-2,pad=540:$height:0:0:black,tpad=stop_mode=clone:stop_duration=$longest[v$i];"
    filters+="[$((2 * i + 1)):v][v$i]vstack[c$i];"
    stack+="[c$i]"
    i=$((i + 1))
  done
  filters+="${stack}hstack=inputs=$i[out]"
  ffmpeg -y -v error "${args[@]}" -filter_complex "$filters" -map "[out]" -t "$longest" \
    -c:v libx264 -pix_fmt yuv420p -movflags +faststart "$out"
  echo "wrote $out"
}

side_by_side "$OUT/web-side-by-side.mp4" 960 "${web_inputs[@]}"
[ ${#ios_inputs[@]} -gt 0 ] && side_by_side "$OUT/ios-side-by-side.mp4" 786 "${ios_inputs[@]}"
