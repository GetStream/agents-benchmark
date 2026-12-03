#!/usr/bin/env bash
# Installs the acceptance harness in $BENCH_ROOT/harness, away from the build
# directories, so a build sees only its acceptance/run.sh wrapper.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
BENCH_ROOT=${BENCH_ROOT:-/Users/Shared/agents-bench}
H="$BENCH_ROOT/harness"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

mkdir -p "$H/bin" "$BENCH_ROOT/runs"
rsync -a --delete --exclude node_modules --exclude test-results "$HERE/acceptance/" "$H/acceptance/"
cp "$REPO/shared/questions.yaml" "$REPO/shared/fixtures/orders.json" "$H/"

(cd "$HERE/acceptance" && go mod tidy && \
  go build -o "$H/bin/orders-api" ./cmd/orders-api && \
  go build -o "$H/bin/uiquestions" ./cmd/uiquestions && \
  go test -c -o "$H/bin/backend.test" ./backend)

(cd "$H/acceptance/web" && npm install --no-audit --no-fund && \
  PLAYWRIGHT_BROWSERS_PATH="$H/ms-playwright" npx playwright install chromium)

if [ "${SKIP_IOS:-}" != 1 ]; then
  (cd "$H/acceptance/ios" && xcodegen generate --quiet && \
    xcodebuild build-for-testing -project AcceptanceRunner.xcodeproj -scheme AcceptanceUITests \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath "$H/ios-runner" -quiet)
fi

echo "harness installed in $H"
