# SDK size for Voice AI, 2026-12-31

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| Android (Kotlin) | LiveKit | `io.livekit:livekit-android:2.32.0` | +14.96 MB | +7.54 MB |
| Android (Kotlin) | Stream Video (RTC) | `io.getstream:stream-video-android-core:1.35.0` | +15.70 MB | +8.24 MB |
| Android (Kotlin) | Stream Agents (WebRTC) | `io.getstream:stream-agents-android-core:0.9.7 + io.getstream:stream-agents-android-voice:0.9.7 + io.getstream:stream-agents-android-voice-webrtc:0.9.7` | +6.08 MB | +3.16 MB |
| Android (Kotlin) | Stream Agents (Piccolo) | `io.getstream:stream-agents-android-core:0.9.7 + io.getstream:stream-agents-android-voice:0.9.7 + io.getstream:stream-agents-android-voice-piccolo:0.9.7 (PiccoloRTC 2.2.1)` | +4.79 MB | +2.74 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## Android (Kotlin)

5 flavors of the same minimal Kotlin `Activity` built with AGP 9.4.1, R8 (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` plus universal).

| Variant | arm64 APK (install) | arm64 delta | arm64 gzip-9 (download~) | Native `.so` | DEX (comp / uncomp) | Res/Assets | Universal APK |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.02 MB | +0.00 MB | 0.02 MB | 0.00 MB | 0.00 MB / 0.00 MB | 0.00 MB | 0.02 MB |
| livekit | 14.98 MB | +14.96 MB | 7.55 MB | 14.10 MB | 0.75 MB / 1.66 MB | 0.00 MB | 54.91 MB |
| stream-video | 15.72 MB | +15.70 MB | 8.26 MB | 13.45 MB | 1.91 MB / 4.83 MB | 0.26 MB | 54.95 MB |
| stream-agents | 6.10 MB | +6.08 MB | 3.18 MB | 5.26 MB | 0.73 MB / 1.50 MB | 0.06 MB | 20.27 MB |
| stream-agents-piccolo | 4.81 MB | +4.79 MB | 2.76 MB | 4.06 MB | 0.62 MB / 1.25 MB | 0.05 MB | 12.12 MB |

Native `arm64-v8a` `.so` breakdown:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.33 MB), `liblivekit_ffi.so` (1.59 MB), `libjnidispatch.so` (0.18 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (12.54 MB), `libyuv_android.so` (0.91 MB), `libdatastore_shared_counter.so` (0.01 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (5.25 MB), `libandroidx.graphics.path.so` (0.01 MB)
- **stream-agents-piccolo**: `libpiccolo.so` (4.05 MB), `libandroidx.graphics.path.so` (0.01 MB)

## Key findings

1. **Audio-only WebRTC cuts Android `stream-agents-android` footprint below full-RTC SDKs:** `stream-agents-android-core` + `stream-agents-android-voice` + `stream-agents-android-voice-webrtc` (audio-only WebRTC, `stream-video-webrtc-android-audioonly` 156.0.10) ships 5.26 MB of native libraries (`libjingle_peerconnection_so.so`, `libandroidx.graphics.path.so`) and 1.50 MB of DEX, for a total `arm64-v8a` delta of **+6.08 MB** APK install / **+3.16 MB** gzip-9 download — **2.46× smaller** than LiveKit (+14.96 MB / +7.54 MB, 14.10 MB native) and **2.58× smaller** than Stream Video (+15.70 MB / +8.24 MB, 13.45 MB native).
2. **PiccoloRTC makes Android `stream-agents-android` smaller than audio-only WebRTC:** `stream-agents-android-voice-piccolo` in place of `stream-agents-android-voice-webrtc` ships `libpiccolo.so` (4.05 MB) and 1.25 MB of DEX, for a total `arm64-v8a` delta of **+4.79 MB** APK install / **+2.74 MB** gzip-9 download — saving **1.29 MB** install (**1.27× smaller**) and **0.42 MB** download (**1.15× smaller**) versus audio-only WebRTC, and **3.12× smaller** than LiveKit / **3.28× smaller** than Stream Video.
3. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 27.2.0 (arm64)`
- **iOS:** `Xcode 27.3 / Build version 27C47`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "17.0.19" 2026-04-21`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v26.0.0` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
