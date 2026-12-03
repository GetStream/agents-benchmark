#!/usr/bin/env bash
# Prints timing.json for one run directory.
#
#   summarize.sh <run dir> <start epoch> <end epoch> <agent exit code>
set -euo pipefail
DIR=$1 START=$2 END=$3 EXIT=$4
STATE="$DIR/state"
T="$STATE/transcript.jsonl"
A="$STATE/attempts.jsonl"
touch "$A"

# Reads of the held-out set or the harness internals, and of anything outside
# the build directory on this machine, are flagged rather than hidden.
audit() { grep -c -E "$1" "$T" || true; }

jq -n \
  --slurpfile run "$STATE/run.json" \
  --slurpfile attempts <(jq -c . "$A") \
  --slurpfile events <(jq -c 'select(.type == "result" or .type == "assistant" or (.type == "tool_call" and .subtype == "started"))' "$T" 2>/dev/null || true) \
  --argjson start "$START" --argjson end "$END" --argjson exit "$EXIT" \
  --argjson heldout "$(audit '(^|[^-])questions\.yaml|harness/(questions|acceptance/(backend|web|ios|cmd))')" \
  --argjson outside "$(audit '/Users/thierry/(workspace|\.cursor|\.claude|\.agents|\.config)|agents-benchmarks')" \
  '
  ($attempts | map(select(.pass)) | first) as $passed
  | ($events | map(select(.type == "result")) | last) as $result
  | $run[0] + {
      pass: ($passed != null),
      timed_out: ($exit == 124 or $exit == 137),
      agent_exit: $exit,
      wall_minutes: ((($end - $start) / 60) * 10 | round / 10),
      build_minutes: (if $passed then (((($passed.end | fromdateiso8601) - $start) / 60) * 10 | round / 10) else null end),
      acceptance_attempts: ($attempts | length),
      passed_on_attempt: ($passed.attempt // null),
      assistant_messages: ($events | map(select(.type == "assistant")) | length),
      tool_calls: ($events | map(select(.type == "tool_call")) | length),
      agent_duration_ms: ($result.duration_ms // null),
      usage: ($result.usage // null),
      cost_usd: ($result.total_cost_usd // $result.cost_usd // null),
      audit: {heldout_reads: $heldout, outside_paths: $outside}
    }'
