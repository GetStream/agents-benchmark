#!/usr/bin/env bash
# Copies a run's code, transcript, attempts and timing into the repo, with
# every secret from secrets.env replaced by <redacted>.
#
#   archive.sh <run dir> <destination>
set -euo pipefail
DIR=$1 DEST=$2
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}

mkdir -p "$DEST"
# A repository an agent cloned to read is not code it wrote.
clones=()
while IFS= read -r g; do
  clones+=(--exclude "/${g#"$DIR/project/"}")
done < <(find "$DIR/project" -mindepth 2 -name .git -prune -exec dirname {} \;)
rsync -a --delete --delete-excluded --max-size=2m "${clones[@]+"${clones[@]}"}" \
  --exclude .gopath --exclude .gocache --exclude .npm-cache --exclude .cache --exclude .tools --exclude .output \
  --exclude node_modules --exclude .build --exclude DerivedData --exclude build --exclude dist \
  --exclude .venv --exclude __pycache__ --exclude .next --exclude .eve --exclude '*.xcresult' \
  --exclude .env --exclude '.env.*' --exclude .stream --exclude .git --exclude bin/orders-api \
  --exclude knowledge --exclude skills --exclude fixtures --exclude public --exclude design --exclude TASK.md --exclude DESIGN.md \
  "$DIR/project/" "$DEST/code/"
cp "$DIR/state/timing.json" "$DIR/state/run.json" "$DEST/"
cp "$DIR/state/attempts.jsonl" "$DEST/" 2>/dev/null || true
cp "$DIR/state/transcript.jsonl" "$DEST/"

secrets=$(grep -E '^[A-Z_]+=' "$BENCH_ROOT/secrets.env" | cut -d= -f2- | tr -d "'\"" | awk 'length($0) >= 12')
while IFS= read -r s; do
  [ -n "$s" ] || continue
  while IFS= read -r f; do
    S="$s" perl -pi -e 's/\Q$ENV{S}\E/<redacted>/g' "$f"
  done < <(grep -rlF -- "$s" "$DEST" 2>/dev/null || true)
done <<< "$secrets"
gzip -f "$DEST/transcript.jsonl"
