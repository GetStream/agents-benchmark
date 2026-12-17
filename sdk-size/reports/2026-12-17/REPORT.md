# SDK size for Voice AI, 2026-12-17

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| iOS (Swift) | LiveKit | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | +19.25 MB | +8.49 MB |
| iOS (Swift) | Stream Video (RTC) | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | +21.31 MB | +9.04 MB |
| iOS (Swift) | Stream Agents | `GetStream/stream-agents-swift PR #14 @ 7db5536 (StreamAgentsCore + StreamAgentsVoice)` | +7.34 MB | +3.17 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## iOS (Swift)

Four targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM).

| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| baseline | 0.08 MB | +0.00 MB | 0.01 MB | +0.00 MB | 0.08 MB | none |
| livekit | 19.32 MB | +19.25 MB | 8.51 MB | +8.49 MB | 5.00 MB | `LiveKitWebRTC.framework` (12.35 MB), `RustLiveKitFFI.framework` (1.97 MB) |
| stream-video | 21.39 MB | +21.31 MB | 9.05 MB | +9.04 MB | 8.42 MB | `StreamWebRTC.framework` (12.97 MB) |
| stream-agents | 7.42 MB | +7.34 MB | 3.18 MB | +3.17 MB | 3.21 MB | `StreamWebRTCAudioOnly.framework` (4.21 MB) |

## Key findings

1. **Audio-only WebRTC cuts iOS `StreamAgents` footprint below full-RTC SDKs:** `StreamAgents` (`StreamAgentsCore` + `StreamAgentsVoice` with the `Voice` trait) embeds 4.21 MB of native frameworks (`StreamWebRTCAudioOnly.framework`) and 3.21 MB of main binary, for a total `arm64` delta of **+7.34 MB** install / **+3.17 MB** `.ipa` download — **2.62× smaller** than LiveKit (+19.25 MB / +8.49 MB, 14.32 MB embedded frameworks) and **2.90× smaller** than Stream Video (+21.31 MB / +9.04 MB, 12.97 MB embedded WebRTC).
2. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 25.6.0 (arm64)`
- **iOS:** `Xcode 27.1 / Build version 27A9275`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "21.0.10" 2026-01-20`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v24.11.1` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
