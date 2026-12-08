#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET="${1:-all}"
DATE_STR="${BENCH_DATE:-$(date +%Y-%m-%d)}"

run_android() {
  echo ">>> [1/4] Android (Kotlin)"
  "$DIR/android/build.sh"
}

run_ios() {
  echo ">>> [2/4] iOS (Swift)"
  "$DIR/ios/build.sh"
}

run_flutter() {
  echo ">>> [3/4] Flutter (Dart)"
  "$DIR/flutter/build.sh"
}

run_rn() {
  echo ">>> [4/4] React Native"
  "$DIR/react-native/build.sh"
}

case "$TARGET" in
  all)
    run_android
    run_ios
    run_flutter
    run_rn
    ;;
  android) run_android ;;
  ios) run_ios ;;
  flutter) run_flutter ;;
  react-native|rn) run_rn ;;
  measure) ;;
  *)
    echo "Usage: $0 [all|android|ios|flutter|react-native|measure]" >&2
    exit 1
    ;;
esac

python3 "$DIR/measure.py" --date "$DATE_STR"
