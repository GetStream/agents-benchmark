#!/usr/bin/env bash
# Runs one build: headless Cursor (Opus 5.5) builds TASK.md with one framework
# in a clean directory until its acceptance suite passes, or 3 hours pass.
#
#   run.sh <stream|langchain|eve> <n>
#
# Needs setup.sh run once, and $BENCH_ROOT/secrets.env with CURSOR_API_KEY,
# OPENAI_API_KEY, STREAM_API_KEY and STREAM_API_SECRET (a Stream app used only
# by this benchmark). MODEL is the cursor-agent model id.
set -euo pipefail

FRAMEWORK=$1
N=$2
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
MODEL=${MODEL:?set MODEL to the cursor-agent id of Opus 5.5}
CAP=${CAP:-3h}
GRACE_AFTER_PASS=${GRACE_AFTER_PASS:-600}

case $FRAMEWORK in
  stream) idx=0 ;;
  langchain) idx=1 ;;
  eve) idx=2 ;;
  *) echo "unknown framework $FRAMEWORK" >&2; exit 2 ;;
esac
RUN="$FRAMEWORK-$N"
BASE=$((21000 + idx * 100 + N * 10))
DIR="$BENCH_ROOT/runs/$RUN"
PROJECT="$DIR/project"
STATE="$DIR/state"

set -a
# shellcheck disable=SC1091
source "$BENCH_ROOT/secrets.env"
set +a

for v in CURSOR_API_KEY OPENAI_API_KEY STREAM_API_KEY STREAM_API_SECRET; do
  [ -n "${!v:-}" ] || { echo "$v is empty in $BENCH_ROOT/secrets.env" >&2; exit 1; }
done
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list runtimes > /dev/null 2>&1 \
  || { echo "Xcode is not usable (accept its license: sudo xcodebuild -license accept)" >&2; exit 1; }
[ -n "$(find "$BENCH_ROOT/harness/ios-runner/Build/Products" -name '*.xctestrun' 2>/dev/null)" ] \
  || { echo "the XCUITest runner is not built; run setup.sh" >&2; exit 1; }
CURSOR_API_KEY="$CURSOR_API_KEY" /Users/thierry/.local/bin/cursor-agent --list-models 2>&1 | grep -qF -- "${MODEL%%[*}" \
  || { echo "cursor-agent is not authenticated, or has no model $MODEL" >&2; exit 1; }

if [ -e "$PROJECT" ]; then
  [ "${FORCE:-}" = 1 ] || { echo "$PROJECT exists; FORCE=1 replaces it" >&2; exit 1; }
  chmod -R u+w "$DIR" && rm -rf "$DIR"
fi
mkdir -p "$PROJECT" "$DIR/home" "$DIR/tmp" "$STATE"

d=$PROJECT
while [ "$d" != / ]; do
  d=$(dirname "$d")
  for f in AGENTS.md CLAUDE.md .cursor .cursorrules .claude .agents .git; do
    if [ -e "$d/$f" ]; then echo "refusing: $d/$f would leak into the build" >&2; exit 1; fi
  done
done

cp "$HERE/TASK.md" "$HERE/DESIGN.md" "$PROJECT/"
cp -R "$HERE/design" "$PROJECT/"
cp "$HERE/frameworks/$FRAMEWORK.md" "$PROJECT/FRAMEWORK.md"
cp -R "$REPO/shared/knowledge" "$REPO/shared/skills" "$PROJECT/"
mkdir -p "$PROJECT/fixtures" "$PROJECT/public" "$PROJECT/bin" "$PROJECT/acceptance"
cp "$REPO/shared/fixtures/orders.json" "$REPO/shared/fixtures/README.md" "$PROJECT/fixtures/"
cp "$HERE/public/sample-questions.yaml" "$PROJECT/public/"
cp "$BENCH_ROOT/harness/bin/orders-api" "$PROJECT/bin/"
cat > "$PROJECT/acceptance/run.sh" <<EOF
#!/usr/bin/env bash
# The acceptance suite for TASK.md. Run it as is; do not read or change what it calls.
exec "$BENCH_ROOT/harness/acceptance/run.sh" "$PROJECT" "$RUN" "$BASE"
EOF
chmod +x "$PROJECT/acceptance/run.sh"
UDID=$(DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer "$BENCH_ROOT/harness/acceptance/simulator.sh" "agents-bench-$RUN")
{
  echo "OPENAI_API_KEY=$OPENAI_API_KEY"
  echo "DEV_PORT_FIRST=$((BASE + 3))"
  echo "DEV_PORT_LAST=$((BASE + 9))"
  echo "IOS_SIMULATOR_UDID=$UDID"
  if [ "$FRAMEWORK" = stream ]; then
    echo "STREAM_API_KEY=$STREAM_API_KEY"
    echo "STREAM_API_SECRET=$STREAM_API_SECRET"
  fi
} > "$PROJECT/.env"
chmod 600 "$PROJECT/.env"
printf '[user]\n\tname = Benchmark\n\temail = bench@example.com\n[init]\n\tdefaultBranch = main\n' > "$DIR/home/.gitconfig"

# cursor-agent stores its session in the default keychain. Without one in the
# empty HOME, macOS asks the person at the screen to pick one; a throwaway
# keychain of the run's own answers instead, and the user's stays untouched.
mkdir -p "$DIR/home/Library/Keychains"
env -i HOME="$DIR/home" PATH=/usr/bin:/bin sh -c '
  k="$HOME/Library/Keychains/login.keychain-db"
  security create-keychain -p bench "$k" &&
  security list-keychains -d user -s "$k" &&
  security default-keychain -d user -s "$k" &&
  security set-keychain-settings "$k"'

NODE_BIN=$(dirname "$(command -v node)")
AGENT_PATH="$NODE_BIN:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if [ "$FRAMEWORK" = stream ]; then
  mkdir -p "$DIR/home/.local/bin"
  HOME="$DIR/home" STREAM_CLI_CHANNEL="${STREAM_CLI_CHANNEL:-}" STREAM_CLI_BIN_DIR="$DIR/home/.local/bin" PATH="$AGENT_PATH" \
    sh -c 'curl -fsSL https://getstream.io/cli.sh | bash' >/dev/null
  AGENT_PATH="$DIR/home/.local/bin:$AGENT_PATH"
  (cd "$DIR/home" && HOME="$DIR/home" PATH="$AGENT_PATH" getstream skills --universal)
  if [ -n "${STREAM_SKILLS_OVERLAY:-}" ] && [ -d "$STREAM_SKILLS_OVERLAY" ]; then
    cp -R "$STREAM_SKILLS_OVERLAY"/. "$DIR/home/.agents/skills/"
  fi
fi
PROMPT=$(cat "$HERE/PROMPT.txt")

start_epoch=$(date +%s)
jq -n --arg framework "$FRAMEWORK" --argjson n "$N" --arg model "$MODEL" --arg cap "$CAP" \
  --arg started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg commit "$(git -C "$REPO" rev-parse HEAD)" \
  --argjson port_base "$BASE" --arg agent_version "$(/Users/thierry/.local/bin/cursor-agent --version)" \
  '{framework:$framework,n:$n,model:$model,cap:$cap,started:$started,benchmark_commit:$commit,port_base:$port_base,cursor_agent:$agent_version}' \
  > "$STATE/run.json"

echo "$RUN: building in $PROJECT (ports $BASE-$((BASE + 2)), cap $CAP)"
trap 'echo "run.sh exited with $? at line $LINENO" >> "$STATE/runner.log"' EXIT
set -m
(cd "$PROJECT" && exec env -i HOME="$DIR/home" TMPDIR="$DIR/tmp" PATH="$AGENT_PATH" TERM=dumb LANG=en_US.UTF-8 \
  DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CURSOR_API_KEY="$CURSOR_API_KEY" \
  timeout --signal=TERM --kill-after=60 "$CAP" /Users/thierry/.local/bin/cursor-agent -p --force --trust \
    --model "$MODEL" --output-format stream-json --workspace "$PROJECT" "$PROMPT") \
  > "$STATE/transcript.jsonl" 2> "$STATE/agent.stderr" &
agent=$!
set +m
echo "agent pid and process group $agent" >> "$STATE/runner.log"

(
  while kill -0 "$agent" 2>/dev/null; do
    if jq -e 'select(.pass)' "$STATE/attempts.jsonl" >/dev/null 2>&1; then
      sleep "$GRACE_AFTER_PASS"
      kill -TERM "$agent" 2>/dev/null
      break
    fi
    sleep 10
  done
) &
watcher=$!

set +e
wait "$agent"
agent_exit=$?
kill "$watcher" 2>/dev/null
end_epoch=$(date +%s)
echo "agent exited with $agent_exit" >> "$STATE/runner.log"

kill -TERM -- "-$agent" 2>/dev/null
"$HERE/finish.sh" "$FRAMEWORK" "$N" "$start_epoch" "$end_epoch" "$agent_exit"
