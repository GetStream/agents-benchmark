# SDK size for Voice AI, 2026-12-18

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| Android (Kotlin) | LiveKit | `io.livekit:livekit-android:2.31.0` | +14.88 MB | +7.51 MB |
| Android (Kotlin) | Stream Video (RTC) | `io.getstream:stream-video-android-core:1.35.0` | +15.70 MB | +8.24 MB |
| Android (Kotlin) | Stream Agents | `io.getstream:stream-agents-android-core:0.9.4 + io.getstream:stream-agents-android-voice:0.9.4` | +6.08 MB | +3.15 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## Android (Kotlin)

Four flavors of the same minimal Kotlin `Activity` built with AGP 9.4.1, R8 (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` plus universal).

| Variant | arm64 APK (install) | arm64 delta | arm64 gzip-9 (download~) | Native `.so` | DEX (comp / uncomp) | Res/Assets | Universal APK |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.02 MB | +0.00 MB | 0.02 MB | 0.00 MB | 0.00 MB / 0.00 MB | 0.00 MB | 0.02 MB |
| livekit | 14.90 MB | +14.88 MB | 7.53 MB | 14.04 MB | 0.75 MB / 1.65 MB | 0.00 MB | 54.68 MB |
| stream-video | 15.72 MB | +15.70 MB | 8.26 MB | 13.45 MB | 1.91 MB / 4.83 MB | 0.26 MB | 54.95 MB |
| stream-agents | 6.10 MB | +6.08 MB | 3.17 MB | 5.26 MB | 0.73 MB / 1.49 MB | 0.05 MB | 20.27 MB |

Native `arm64-v8a` `.so` breakdown:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.27 MB), `liblivekit_ffi.so` (1.59 MB), `libjnidispatch.so` (0.18 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (12.54 MB), `libyuv_android.so` (0.91 MB), `libdatastore_shared_counter.so` (0.01 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (5.25 MB), `libandroidx.graphics.path.so` (0.01 MB)

Correction to the 2026-12-17 report: that run built `stream-agents` against a local, `arm64-v8a`-only build of the audio-only WebRTC (`156.0.7-ao4`, labelled `156.0.9` in the report), so its `stream-agents` universal APK (6.16 MB) was understated; the published `stream-video-webrtc-android-audioonly` 156.0.10 measured here ships four ABIs. The `arm64-v8a` figures of the two reports are comparable.

## Key findings

1. **Audio-only WebRTC cuts Android `stream-agents-android` footprint below full-RTC SDKs:** `stream-agents-android-core` + `stream-agents-android-voice` (audio-only WebRTC, `stream-video-webrtc-android-audioonly` 156.0.10) ships 5.26 MB of native libraries (`libjingle_peerconnection_so.so`, `libandroidx.graphics.path.so`) and 1.49 MB of DEX, for a total `arm64-v8a` delta of **+6.08 MB** APK install / **+3.15 MB** gzip-9 download — **2.45× smaller** than LiveKit (+14.88 MB / +7.51 MB, 14.04 MB native) and **2.58× smaller** than Stream Video (+15.70 MB / +8.24 MB, 13.45 MB native).
2. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 27.2.0 (arm64)`
- **iOS:** `Xcode 27.3 / Build version 27C47`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "21.0.8" 2025-07-15`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v26.0.0` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
