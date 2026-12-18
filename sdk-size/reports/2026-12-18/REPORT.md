# SDK size for Voice AI, 2026-12-18

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

This run measured only part of the suite; not measured here: Flutter (Dart). See earlier reports in `reports/` for those platforms.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| Android (Kotlin) | LiveKit | `io.livekit:livekit-android:2.31.0` | +14.88 MB | +7.51 MB |
| Android (Kotlin) | Stream Video (RTC) | `io.getstream:stream-video-android-core:1.35.0` | +15.70 MB | +8.24 MB |
| Android (Kotlin) | Stream Agents | `io.getstream:stream-agents-android-core:0.9.4 + io.getstream:stream-agents-android-voice:0.9.4` | +6.08 MB | +3.15 MB |
| iOS (Swift) | LiveKit | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | +19.25 MB | +8.50 MB |
| iOS (Swift) | Stream Video (RTC) | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | +21.33 MB | +9.05 MB |
| iOS (Swift) | Stream Agents | `GetStream/stream-agents-swift PR #14 @ 7db5536 (StreamAgentsCore + StreamAgentsVoice)` | +7.33 MB | +3.17 MB |
| React Native (Android arm64 + JS) | LiveKit | `@livekit/react-native@3.2.0 + livekit-client@2.26.3 + @livekit/react-native-webrtc@150.2.0` | +12.71 MB | +6.32 MB |
| React Native (Android arm64 + JS) | Stream Video (RTC) | `@stream-io/video-react-native-sdk@1.49.1 + @stream-io/react-native-webrtc@156.0.1` | +14.83 MB | +7.05 MB |
| React Native (Android arm64 + JS) | Stream Agents | `@stream-io/stream-agents@0.9.5 + @stream-io/video-react-native-sdk@1.49.1 + @stream-io/react-native-webrtc@156.0.1` | +14.88 MB | +7.10 MB |
| React Native (Android arm64 + JS) | Stream Agents voice, audio-only | `@stream-io/stream-agents@0.9.7/voice + @stream-io/stream-agents-react-native@0.9.7/voice + @stream-io/react-native-webrtc-audio-only@156.0.2` | +5.64 MB | +2.74 MB |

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

## iOS (Swift)

Four targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM).

| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| baseline | 0.08 MB | +0.00 MB | 0.01 MB | +0.00 MB | 0.08 MB | none |
| livekit | 19.32 MB | +19.25 MB | 8.51 MB | +8.50 MB | 5.00 MB | `LiveKitWebRTC.framework` (12.35 MB), `RustLiveKitFFI.framework` (1.97 MB) |
| stream-video | 21.40 MB | +21.33 MB | 9.06 MB | +9.05 MB | 8.43 MB | `StreamWebRTC.framework` (12.97 MB) |
| stream-agents | 7.40 MB | +7.33 MB | 3.19 MB | +3.17 MB | 3.21 MB | `StreamWebRTCAudioOnly.framework` (4.19 MB) |

## React Native

Measured across all three layers a React Native mobile app ships: (1) minified, tree-shaken JavaScript bundle (`esbuild`, externalizing shared React Native host modules identically across variants), (2) Android `arm64-v8a` release APK containing the exact native Maven dependencies declared by each package's `android/build.gradle` plus the minified JS bundle in `assets/index.android.bundle`, and (3) the `ios-arm64` device slice of the WebRTC XCFramework pinned by each package's `.podspec`.

| Variant | JS bundle (min) | JS bundle (gzip-9) | Android arm64 APK delta | Android gzip-9 delta | iOS `arm64` WebRTC slice (install / zip) |
| --- | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.1 KB | 0.1 KB | +0.00 MB | +0.00 MB | 0.00 MB / 0.00 MB |
| livekit | 913.3 KB | 247.1 KB | +12.71 MB | +6.32 MB | 12.35 MB / 5.69 MB |
| stream-video | 857.5 KB | 249.8 KB | +14.83 MB | +7.05 MB | 12.96 MB / 5.97 MB |
| stream-agents | 1013.0 KB | 298.6 KB | +14.88 MB | +7.10 MB | 12.96 MB / 5.97 MB |
| stream-agents-voice | 497.8 KB | 151.2 KB | +5.64 MB | +2.74 MB | 4.19 MB / 1.94 MB |

Native `arm64-v8a` `.so` libraries pulled by the React Native Android modules:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.27 MB), `libnoise.so` (0.02 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (13.42 MB), `libyuv_android.so` (0.91 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (13.42 MB), `libyuv_android.so` (0.91 MB)
- **stream-agents-voice**: `libjingle_peerconnection_so.so` (5.25 MB)

Caveat on React Native: the Android APK and iOS XCFramework measurements capture the native WebRTC, libyuv, noise-suppression, and audio-routing binaries plus the JS bundle, and omit the thin React Native native-module bridge wrapper source files (Java/Kotlin/ObjC glue, typically ~100–250 KB) because a full React Native host app (`react-native` + Hermes) is identical across all variants.

`stream-agents-voice` is voice on React Native without Stream Video: core `@stream-io/stream-agents/voice` (its own audio-only call client), the React Native SDK's `./voice` entry (registers the React Native media platform and resolves WebRTC), and `@stream-io/react-native-webrtc-audio-only`. Its JS entry starts a `VoiceSession`, joins, unmutes and leaves. Its Android flavor carries `io.getstream:stream-video-webrtc-android-audioonly` 156.0.10 and `androidx.browser` 1.9.0 (the React Native SDK's own Maven dependency); its iOS column is `StreamWebRTCAudioOnly.xcframework` 156.0.10, which the audio-only package's podspec pins. The `stream-agents` variant, by contrast, measures `@stream-io/stream-agents/video` on the Stream Video React Native SDK and does not include `@stream-io/stream-agents-react-native` at all.

It installs what the React Native docs install for a voice call (`npm install @stream-io/stream-agents @stream-io/stream-agents-react-native` plus `@stream-io/react-native-webrtc-audio-only`; docs source: `GetStream/getstream.io` `content/docs/agents/react-native.md` at `6c458ac`, merged in GetStream/getstream.io#1834, not yet deployed), and its entry follows the docs' headless voice example: `import "@stream-io/stream-agents-react-native/voice"` before the call's code, then `VoiceSession` from `@stream-io/stream-agents/voice`. Published packages measured:

- `@stream-io/stream-agents@0.9.7`
- `@stream-io/stream-agents-react-native@0.9.7`
- `@stream-io/react-native-webrtc-audio-only@156.0.2` (pins WebRTC 156.0.10: `io.getstream:stream-video-webrtc-android-audioonly:156.0.10` on Android, `StreamWebRTCAudioOnly.xcframework` 156.0.10 on iOS)

Not counted, as for the other variants: the React Native SDK's own Kotlin and Swift sources (only the Maven dependencies its `build.gradle` declares are), and the optional peers the docs add for `VoiceView` and the composer (`@shopify/react-native-skia` draws the voice glow, `@react-native-community/netinfo` the offline banner): this entry is headless. esbuild tree-shakes the React Native SDK's `./voice` entry; Metro does not, so an app's bundle keeps its voice views as well. The `stream-agents` iOS column is the full `WebRTC.xcframework` 156.0.7 that `@stream-io/react-native-webrtc@156.0.1` pins; the full 156.0.10 slice is within 100 bytes of it.

| `stream-agents-voice` vs `stream-agents` | voice | stream-agents | delta |
| --- | ---: | ---: | ---: |
| JS bundle (min) | 497,774 B | 1,012,973 B | -0.52 MB (-51%) |
| JS bundle (gzip-9) | 151,161 B | 298,642 B | -0.15 MB (-49%) |
| Android arm64 APK | 5,652,553 B | 14,898,251 B | -9.25 MB (-62%) |
| Android arm64 gzip-9 | 2,756,906 B | 7,115,622 B | -4.36 MB (-61%) |
| iOS arm64 WebRTC slice | 4,191,941 B | 12,964,702 B | -8.77 MB (-68%) |

## Key findings

1. **Audio-only WebRTC cuts iOS `StreamAgents` footprint below full-RTC SDKs:** `StreamAgents` (`StreamAgentsCore` + `StreamAgentsVoice` with the `Voice` trait) embeds 4.19 MB of native frameworks (`StreamWebRTCAudioOnly.framework`) and 3.21 MB of main binary, for a total `arm64` delta of **+7.33 MB** install / **+3.17 MB** `.ipa` download — **2.63× smaller** than LiveKit (+19.25 MB / +8.50 MB, 14.32 MB embedded frameworks) and **2.91× smaller** than Stream Video (+21.33 MB / +9.05 MB, 12.97 MB embedded WebRTC).
2. **Audio-only WebRTC cuts Android `stream-agents-android` footprint below full-RTC SDKs:** `stream-agents-android-core` + `stream-agents-android-voice` (audio-only WebRTC, `stream-video-webrtc-android-audioonly` 156.0.10) ships 5.26 MB of native libraries (`libjingle_peerconnection_so.so`, `libandroidx.graphics.path.so`) and 1.49 MB of DEX, for a total `arm64-v8a` delta of **+6.08 MB** APK install / **+3.15 MB** gzip-9 download — **2.45× smaller** than LiveKit (+14.88 MB / +7.51 MB, 14.04 MB native) and **2.58× smaller** than Stream Video (+15.70 MB / +8.24 MB, 13.45 MB native).
3. **Voice without Stream Video on React Native:** `stream-agents-voice` adds **+5.64 MB** Android `arm64-v8a` install / **+2.74 MB** gzip-9 download, against +14.88 MB / +7.10 MB for `stream-agents` on the Stream Video SDK (2.64× smaller, and 2.26× smaller than LiveKit (+12.71 MB)). Its JS bundle is 151.2 KB gzipped against 298.6 KB. On iOS the audio-only WebRTC slice is 4.19 MB against 12.96 MB.
4. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 27.2.0 (arm64) for Android (Kotlin), Darwin 27.3.0 (arm64) for iOS and React Native`
- **iOS:** `Xcode 27.3 / Build version 27C47`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "21.0.8" 2025-07-15 for Android (Kotlin), openjdk version "17.0.21.1" 2026-11-17 for React Native`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v24.24.0` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
