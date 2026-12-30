#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUILD_DIR="$DIR/build"
mkdir -p "$BUILD_DIR"

build_variant() {
  local name="$1"
  local scheme="$2"
  local vdir="$DIR/$name"
  local out_archive="$BUILD_DIR/$name.xcarchive"
  local derived="$BUILD_DIR/derived-$name"

  echo "=== Building iOS variant: $name ($scheme) ==="
  (cd "$vdir" && xcodegen generate --quiet)
  rm -rf "$out_archive"
  xcodebuild archive \
    -project "$vdir/$scheme.xcodeproj" \
    -scheme "$scheme" \
    -configuration Release \
    -sdk iphoneos \
    -destination "generic/platform=iOS" \
    -archivePath "$out_archive" \
    -derivedDataPath "$derived" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    | tail -n 20
}

if [[ $# -gt 0 ]]; then
  for v in "$@"; do
    case "$v" in
      baseline) build_variant baseline BenchBaseline ;;
      stream-agents) build_variant stream-agents BenchStreamAgents ;;
      stream-agents-piccolo) build_variant stream-agents-piccolo BenchStreamAgentsPiccolo ;;
      stream-video) build_variant stream-video BenchStreamVideo ;;
      livekit) build_variant livekit BenchLiveKit ;;
      *) echo "Unknown variant: $v" >&2; exit 1 ;;
    esac
  done
else
  build_variant baseline BenchBaseline
  build_variant livekit BenchLiveKit
  build_variant stream-video BenchStreamVideo
  build_variant stream-agents BenchStreamAgents
  build_variant stream-agents-piccolo BenchStreamAgentsPiccolo
fi
