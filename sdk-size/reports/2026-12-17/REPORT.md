# SDK size for Voice AI, 2026-12-17

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| Android (Kotlin) | LiveKit | `io.livekit:livekit-android:2.31.0` | +14.88 MB | +7.51 MB |
| Android (Kotlin) | Stream Video (RTC) | `io.getstream:stream-video-android-core:1.35.0` | +15.70 MB | +8.24 MB |
| Android (Kotlin) | Stream Agents | `GetStream/stream-agents-android PR #57 @ 66af586 (stream-agents-android-core + stream-agents-android-voice)` | +6.08 MB | +3.15 MB |
| iOS (Swift) | LiveKit | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | +19.25 MB | +8.49 MB |
| iOS (Swift) | Stream Video (RTC) | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | +21.31 MB | +9.04 MB |
| iOS (Swift) | Stream Agents | `GetStream/stream-agents-swift PR #14 @ 7db5536 (StreamAgentsCore + StreamAgentsVoice)` | +7.34 MB | +3.17 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## Android (Kotlin)

Four flavors of the same minimal Kotlin `Activity` built with AGP 9.4.1, R8 (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` plus universal).

| Variant | arm64 APK (install) | arm64 delta | arm64 gzip-9 (download~) | Native `.so` | DEX (comp / uncomp) | Res/Assets | Universal APK |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.02 MB | +0.00 MB | 0.02 MB | 0.00 MB | 0.00 MB / 0.00 MB | 0.00 MB | 0.02 MB |
| livekit | 14.90 MB | +14.88 MB | 7.53 MB | 14.04 MB | 0.75 MB / 1.65 MB | 0.00 MB | 54.68 MB |
| stream-video | 15.72 MB | +15.70 MB | 8.26 MB | 13.45 MB | 1.91 MB / 4.83 MB | 0.26 MB | 54.95 MB |
| stream-agents | 6.10 MB | +6.08 MB | 3.16 MB | 5.26 MB | 0.72 MB / 1.47 MB | 0.05 MB | 6.16 MB |

Native `arm64-v8a` `.so` breakdown:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.27 MB), `liblivekit_ffi.so` (1.59 MB), `libjnidispatch.so` (0.18 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (12.54 MB), `libyuv_android.so` (0.91 MB), `libdatastore_shared_counter.so` (0.01 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (5.25 MB), `libandroidx.graphics.path.so` (0.01 MB)

## iOS (Swift)

Four targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM).

| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| baseline | 0.08 MB | +0.00 MB | 0.01 MB | +0.00 MB | 0.08 MB | none |
| livekit | 19.32 MB | +19.25 MB | 8.51 MB | +8.49 MB | 5.00 MB | `LiveKitWebRTC.framework` (12.35 MB), `RustLiveKitFFI.framework` (1.97 MB) |
| stream-video | 21.39 MB | +21.31 MB | 9.05 MB | +9.04 MB | 8.42 MB | `StreamWebRTC.framework` (12.97 MB) |
| stream-agents | 7.42 MB | +7.34 MB | 3.18 MB | +3.17 MB | 3.21 MB | `StreamWebRTCAudioOnly.framework` (4.21 MB) |

## Comparison

**Android (Kotlin)**

- vs. previous `stream-agents` (`io.getstream:stream-agents-android-core:0.7.2` in `sdk-size/reports/2026-12-08/`, Stream Video WebRTC):
  - Install delta dropped from **+16.87 MB** → **+6.08 MB** (−10.79 MB / −63.9%)
  - Download delta dropped from **+9.28 MB** → **+3.15 MB** (−6.13 MB / −66.1%)
  - DEX dropped from **7.67 MB** → **1.47 MB** (−6.20 MB / −80.8%) and WebRTC (`libjingle_peerconnection_so.so`) dropped from **12.54 MB** → **5.25 MB** (−7.29 MB / −58.1%)
- vs. `livekit` (2.31.0): **2.45× smaller** install delta (−8.80 MB) and **2.39× smaller** download delta (−4.36 MB)
- vs. `stream-video` (1.35.0): **2.58× smaller** install delta (−9.62 MB) and **2.62× smaller** download delta (−5.09 MB)

**iOS (Swift)**

- vs. previous `StreamAgents` (`GetStream/Vision-Agents v0.8.0 (StreamAgents)` in `sdk-size/reports/2026-12-08/`):
  - Install delta dropped from **+28.91 MB** → **+7.34 MB** (−21.56 MB / −74.6%)
  - Download delta dropped from **+11.81 MB** → **+3.17 MB** (−8.64 MB / −73.1%)
  - Main binary dropped from **15.95 MB** → **3.21 MB** (−12.74 MB / −79.9%) and embedded WebRTC dropped from **12.97 MB** → **4.21 MB** (−8.76 MB / −67.5%)
- vs. `livekit`: **2.62× smaller** install delta (−11.90 MB) and **2.68× smaller** download delta (−5.32 MB)
- vs. `stream-video`: **2.90× smaller** install delta (−13.97 MB) and **2.85× smaller** download delta (−5.87 MB)

## Key findings

1. **Audio-only WebRTC cuts iOS `StreamAgents` footprint below full-RTC SDKs:** `StreamAgents` (`StreamAgentsCore` + `StreamAgentsVoice` with the `Voice` trait) embeds 4.21 MB of native frameworks (`StreamWebRTCAudioOnly.framework`) and 3.21 MB of main binary, for a total `arm64` delta of **+7.34 MB** install / **+3.17 MB** `.ipa` download — **2.62× smaller** than LiveKit (+19.25 MB / +8.49 MB, 14.32 MB embedded frameworks) and **2.90× smaller** than Stream Video (+21.31 MB / +9.04 MB, 12.97 MB embedded WebRTC).
2. **Audio-only WebRTC cuts Android `stream-agents-android` footprint below full-RTC SDKs:** `stream-agents-android-core` + `stream-agents-android-voice` (audio-only WebRTC, `stream-video-webrtc-android-audioonly` 156.0.9) ships 5.26 MB of native libraries (`libjingle_peerconnection_so.so`, `libandroidx.graphics.path.so`) and 1.47 MB of DEX, for a total `arm64-v8a` delta of **+6.08 MB** APK install / **+3.15 MB** gzip-9 download — **2.45× smaller** than LiveKit (+14.88 MB / +7.51 MB, 14.04 MB native) and **2.58× smaller** than Stream Video (+15.70 MB / +8.24 MB, 13.45 MB native).
3. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 25.6.0 (arm64) for iOS, Darwin 27.2.0 (arm64) for Android`
- **iOS:** `Xcode 27.1 / Build version 27A9275`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "21.0.8" 2025-07-15`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v24.11.1` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
