# SDK size for Voice AI, 2026-12-30

This run measures **iOS (Swift)** only, pinning Stream Agents to the released **0.9.5** tag (`c8814da`), which ships Piccolo as the independent `StreamAgentsPiccolo` product. Comparison products stay at LiveKit 2.21.0 and Stream Video 1.58.0.

Every measurement is the delta over an identical minimal SwiftUI baseline app archived with `xcodebuild archive` `arm64` Release and dead-code stripping. Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so the linker retains the real SDK code an app ships.

Stream Agents is reported twice: audio-only WebRTC (`StreamAgentsVoice` + `Voice` trait) and Piccolo (`StreamAgentsPiccolo` + `Piccolo` trait). LiveKit and Stream Video remain the full-RTC comparison products.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| iOS (Swift) | LiveKit | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | +19.25 MB | +8.50 MB |
| iOS (Swift) | Stream Video (RTC) | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | +21.32 MB | +9.04 MB |
| iOS (Swift) | Stream Agents (WebRTC) | `GetStream/stream-agents-swift 0.9.5 (StreamAgentsVoice / WebRTC)` | +7.49 MB | +3.24 MB |
| iOS (Swift) | Stream Agents (Piccolo) | `GetStream/stream-agents-swift 0.9.5 (StreamAgentsPiccolo / PiccoloRTC 2.1.4)` | +4.12 MB | +1.74 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## iOS (Swift)

Targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM).

| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| baseline | 0.08 MB | +0.00 MB | 0.01 MB | +0.00 MB | 0.08 MB | none |
| livekit | 19.32 MB | +19.25 MB | 8.51 MB | +8.50 MB | 5.00 MB | `LiveKitWebRTC.framework` (12.35 MB), `RustLiveKitFFI.framework` (1.97 MB) |
| stream-video | 21.40 MB | +21.32 MB | 9.06 MB | +9.04 MB | 8.43 MB | `StreamWebRTC.framework` (12.97 MB) |
| stream-agents | 7.57 MB | +7.49 MB | 3.25 MB | +3.24 MB | 3.37 MB | `StreamWebRTCAudioOnly.framework` (4.19 MB) |
| stream-agents-piccolo | 4.20 MB | +4.12 MB | 1.75 MB | +1.74 MB | 4.20 MB | none |

## Key findings

1. **Audio-only WebRTC cuts iOS `StreamAgents` footprint below full-RTC SDKs:** `StreamAgents` (`StreamAgentsCore` + `StreamAgentsVoice` with the `Voice` trait) embeds 4.19 MB of native frameworks (`StreamWebRTCAudioOnly.framework`) and 3.37 MB of main binary, for a total `arm64` delta of **+7.49 MB** install / **+3.24 MB** `.ipa` download — **2.57× smaller** than LiveKit (+19.25 MB / +8.50 MB, 14.32 MB embedded frameworks) and **2.85× smaller** than Stream Video (+21.32 MB / +9.04 MB, 12.97 MB embedded WebRTC).
2. **PiccoloRTC cuts iOS `StreamAgents` footprint nearly in half again compared to audio-only WebRTC:** Linking the independent `StreamAgentsPiccolo` product with the `Piccolo` trait links `PiccoloRTC` statically into the main binary (4.20 MB executable, 0 embedded dynamic frameworks), reducing the `arm64` delta to **+4.12 MB** install / **+1.74 MB** `.ipa` download — saving **3.37 MB** install (**1.82× smaller**) and **1.50 MB** download (**1.86× smaller**) versus audio-only WebRTC, and **4.67× smaller** than LiveKit / **5.17× smaller** than Stream Video.
3. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 25.6.0 (arm64)`
- **iOS:** `Xcode 27.3 / Build version 27C47`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "21.0.10" 2026-01-20`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v24.11.1` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
