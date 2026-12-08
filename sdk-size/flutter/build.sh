#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${FLUTTER_IMAGE:-ghcr.io/cirruslabs/flutter:3.44.0}"
VARIANTS=("$@")
if [[ ${#VARIANTS[@]} -eq 0 ]]; then
  VARIANTS=(baseline livekit stream-video stream-agents)
fi

mkdir -p "$DIR/build/out"

# Flutter only ships linux-x64 Android AOT gen_snapshot and NDK/CMake binaries,
# so pin --platform linux/amd64 for consistent builds on both x86_64 and Apple Silicon hosts.
docker run --rm --platform linux/amd64 \
  -v "$DIR":/bench \
  -v sdk-size-flutter-pub:/pub-cache \
  -v sdk-size-flutter-gradle:/root/.gradle \
  -e PUB_CACHE=/pub-cache \
  -w /bench \
  "$IMAGE" \
  bash -c '
    set -euo pipefail
    for v in "$@"; do
      echo "=== Building Flutter variant: $v ==="
      appdir="/tmp/app-$v"
      rm -rf "$appdir"
      flutter create --platforms=android --org io.getstream.bench --project-name sdk_size_bench "$appdir" >/dev/null
      cp "/bench/variants/$v/pubspec.yaml" "$appdir/pubspec.yaml"
      cp "/bench/variants/$v/main.dart" "$appdir/lib/main.dart"
      # Ensure minSdk >= 24 for WebRTC SDKs across all variants identically
      if [[ -f "$appdir/android/app/build.gradle.kts" ]]; then
        sed -i "s/minSdk = flutter.minSdkVersion/minSdk = 24/" "$appdir/android/app/build.gradle.kts"
      fi
      # Allow Gradle toolchain auto-provisioning (e.g. JDK 17 required by stream_video thermal plugin)
      if [[ -f "$appdir/android/settings.gradle.kts" ]]; then
        sed -i "/^plugins {/a\    id(\"org.gradle.toolchains.foojay-resolver-convention\") version \"1.0.0\"" "$appdir/android/settings.gradle.kts"
      fi
      cd "$appdir"
      flutter pub get
      flutter build apk --release --split-per-abi --target-platform android-arm64
      cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "/bench/build/out/$v-arm64-v8a-release.apk"
      ls -lh "/bench/build/out/$v-arm64-v8a-release.apk"
    done
  ' -- "${VARIANTS[@]}"
