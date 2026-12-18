#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"

echo "=== 1. Bundling React Native JS (esbuild, minified + gzip) ==="
(cd "$DIR/js-voice" && npm install --legacy-peer-deps --silent)
(cd "$DIR/js" && npm install --legacy-peer-deps --silent && node bundle.mjs)

echo "=== 2. Copying JS bundles into Android native variants and building release APKs ==="
mkdir -p \
  "$DIR/android-native/app/src/baseline/assets" \
  "$DIR/android-native/app/src/livekit/assets" \
  "$DIR/android-native/app/src/streamVideo/assets" \
  "$DIR/android-native/app/src/streamAgents/assets" \
  "$DIR/android-native/app/src/streamAgentsVoice/assets"
cp "$DIR/js/dist/baseline.bundle.js" "$DIR/android-native/app/src/baseline/assets/index.android.bundle"
cp "$DIR/js/dist/livekit.bundle.js" "$DIR/android-native/app/src/livekit/assets/index.android.bundle"
cp "$DIR/js/dist/stream-video.bundle.js" "$DIR/android-native/app/src/streamVideo/assets/index.android.bundle"
cp "$DIR/js/dist/stream-agents.bundle.js" "$DIR/android-native/app/src/streamAgents/assets/index.android.bundle"
cp "$DIR/js/dist/stream-agents-voice.bundle.js" "$DIR/android-native/app/src/streamAgentsVoice/assets/index.android.bundle"
(cd "$DIR/android-native" && ./gradlew assembleRelease --no-daemon)

echo "=== 3. Measuring iOS arm64 WebRTC XCFramework slices ==="
python3 "$DIR/measure-ios-xcframeworks.py"
