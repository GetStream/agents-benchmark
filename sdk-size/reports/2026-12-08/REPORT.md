# SDK size for Voice AI, 2026-12-08

Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over an identical minimal baseline app built with production release optimization (R8 minification and resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). Every variant wires real voice-call entry points (create client, connect/join, enable microphone, leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships.

Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on every platform.

## Summary (arm64 delta over baseline)

| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |
| --- | --- | --- | ---: | ---: |
| Android (Kotlin) | LiveKit | `io.livekit:livekit-android:2.31.0` | +14.88 MB | +7.51 MB |
| Android (Kotlin) | Stream Video (RTC) | `io.getstream:stream-video-android-core:1.35.0` | +15.70 MB | +8.24 MB |
| Android (Kotlin) | Stream Agents | `io.getstream:stream-agents-android-core:0.7.2` | +16.87 MB | +9.28 MB |
| iOS (Swift) | LiveKit | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | +19.25 MB | +8.49 MB |
| iOS (Swift) | Stream Video (RTC) | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | +21.31 MB | +9.04 MB |
| iOS (Swift) | Stream Agents | `GetStream/Vision-Agents v0.8.0 (StreamAgents)` | +28.91 MB | +11.81 MB |
| Flutter (Android arm64) | LiveKit | `livekit_client: 2.15.0` | +17.10 MB | +8.17 MB |
| Flutter (Android arm64) | Stream Video (RTC) | `stream_video_flutter: 1.8.0` | +17.59 MB | +8.21 MB |
| Flutter (Android arm64) | Stream Agents | `stream_agents: 0.8.0` | +17.91 MB | +8.31 MB |
| React Native (Android arm64 + JS) | LiveKit | `@livekit/react-native@3.2.0 + livekit-client@2.26.3 + @livekit/react-native-webrtc@150.2.0` | +12.71 MB | +6.32 MB |
| React Native (Android arm64 + JS) | Stream Video (RTC) | `@stream-io/video-react-native-sdk@1.48.1 + @stream-io/react-native-webrtc@156.0.0` | +14.83 MB | +7.05 MB |
| React Native (Android arm64 + JS) | Stream Agents | `@stream-io/stream-agents@0.7.2 + @stream-io/video-react-native-sdk@1.48.1 + @stream-io/react-native-webrtc@156.0.0` | +14.87 MB | +7.09 MB |

**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device install size), while Google Play delivers compressed splits over the wire (approximated here by `gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` download size for the thinned `arm64` device slice.

## Android (Kotlin)

Four flavors of the same minimal Kotlin `Activity` built with AGP 9.4.1, R8 (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` plus universal).

| Variant | arm64 APK (install) | arm64 delta | arm64 gzip-9 (download~) | Native `.so` | DEX (comp / uncomp) | Res/Assets | Universal APK |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.02 MB | +0.00 MB | 0.02 MB | 0.00 MB | 0.00 MB / 0.00 MB | 0.00 MB | 0.02 MB |
| livekit | 14.90 MB | +14.88 MB | 7.53 MB | 14.04 MB | 0.75 MB / 1.65 MB | 0.00 MB | 54.68 MB |
| stream-video | 15.72 MB | +15.70 MB | 8.26 MB | 13.45 MB | 1.91 MB / 4.83 MB | 0.26 MB | 54.95 MB |
| stream-agents | 16.89 MB | +16.87 MB | 9.29 MB | 13.46 MB | 2.93 MB / 7.67 MB | 0.38 MB | 56.17 MB |

Native `arm64-v8a` `.so` breakdown:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.27 MB), `liblivekit_ffi.so` (1.59 MB), `libjnidispatch.so` (0.18 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (12.54 MB), `libyuv_android.so` (0.91 MB), `libdatastore_shared_counter.so` (0.01 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (12.54 MB), `libyuv_android.so` (0.91 MB), `libandroidx.graphics.path.so` (0.01 MB), `libdatastore_shared_counter.so` (0.01 MB)

## iOS (Swift)

Four targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM).

| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| baseline | 0.08 MB | +0.00 MB | 0.01 MB | +0.00 MB | 0.08 MB | none |
| livekit | 19.32 MB | +19.25 MB | 8.51 MB | +8.49 MB | 5.00 MB | `LiveKitWebRTC.framework` (12.35 MB), `RustLiveKitFFI.framework` (1.97 MB) |
| stream-video | 21.38 MB | +21.31 MB | 9.05 MB | +9.04 MB | 8.42 MB | `StreamWebRTC.framework` (12.97 MB) |
| stream-agents | 28.98 MB | +28.91 MB | 11.82 MB | +11.81 MB | 15.95 MB | `StreamWebRTC.framework` (12.97 MB) |

## Flutter (Dart, Android arm64-v8a)

Four apps generated from the same `flutter create` template inside `ghcr.io/cirruslabs/flutter:3.44.0` and built with `flutter build apk --release --split-per-abi --target-platform android-arm64` (Dart AOT release compilation, tree-shaking, and Android R8).

| Variant | arm64 APK (install) | Install delta | arm64 gzip-9 (download~) | Download delta | `libapp.so` (Dart AOT) | Other native `.so` | DEX (comp) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| baseline | 14.95 MB | +0.00 MB | 6.93 MB | +0.00 MB | 2.95 MB | 0.00 MB | 0.24 MB |
| livekit | 32.05 MB | +17.10 MB | 15.10 MB | +8.17 MB | 4.79 MB | 14.96 MB | 0.50 MB |
| stream-video | 32.53 MB | +17.59 MB | 15.14 MB | +8.21 MB | 6.29 MB | 13.55 MB | 0.73 MB |
| stream-agents | 32.86 MB | +17.91 MB | 15.24 MB | +8.31 MB | 6.62 MB | 13.55 MB | 0.73 MB |

SDK-added `arm64-v8a` `.so` libraries (excluding `libflutter.so` and `libapp.so`):

- **livekit**: `libjingle_peerconnection_so.so` (12.30 MB), `liblivekit_ffi.so` (2.51 MB), `libdartjni.so` (0.13 MB), `libnoise.so` (0.02 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (13.42 MB), `libdartjni.so` (0.13 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (13.42 MB), `libdartjni.so` (0.13 MB)

## React Native

Measured across all three layers a React Native mobile app ships: (1) minified, tree-shaken JavaScript bundle (`esbuild`, externalizing shared React Native host modules identically across variants), (2) Android `arm64-v8a` release APK containing the exact native Maven dependencies declared by each package's `android/build.gradle` plus the minified JS bundle in `assets/index.android.bundle`, and (3) the `ios-arm64` device slice of the WebRTC XCFramework pinned by each package's `.podspec`.

| Variant | JS bundle (min) | JS bundle (gzip-9) | Android arm64 APK delta | Android gzip-9 delta | iOS `arm64` WebRTC slice (install / zip) |
| --- | ---: | ---: | ---: | ---: | ---: |
| baseline | 0.1 KB | 0.1 KB | +0.00 MB | +0.00 MB | 0.00 MB / 0.00 MB |
| livekit | 913.3 KB | 247.1 KB | +12.71 MB | +6.32 MB | 12.35 MB / 5.69 MB |
| stream-video | 855.4 KB | 249.4 KB | +14.83 MB | +7.05 MB | 12.96 MB / 5.97 MB |
| stream-agents | 992.0 KB | 291.9 KB | +14.87 MB | +7.09 MB | 12.96 MB / 5.97 MB |

Native `arm64-v8a` `.so` libraries pulled by the React Native Android modules:

- **livekit**: `liblkjingle_peerconnection_so.so` (12.27 MB), `libnoise.so` (0.02 MB)
- **stream-video**: `libjingle_peerconnection_so.so` (13.42 MB), `libyuv_android.so` (0.91 MB)
- **stream-agents**: `libjingle_peerconnection_so.so` (13.42 MB), `libyuv_android.so` (0.91 MB)

Caveat on React Native: the Android APK and iOS XCFramework measurements capture the native WebRTC, libyuv, noise-suppression, and audio-routing binaries plus the JS bundle, and omit the thin React Native native-module bridge wrapper source files (Java/Kotlin/ObjC glue, typically ~100–250 KB) because a full React Native host app (`react-native` + Hermes) is identical across all variants.

## Key findings

1. **WebRTC dominates every platform (12–14 MB uncompressed `arm64`):** Across Android, iOS, Flutter, and React Native, the compiled WebRTC native binary accounts for 65%–90% of the total Voice AI SDK footprint for both Stream and LiveKit.
2. **LiveKit adds a Rust FFI native binary on Android, iOS, and Flutter:** LiveKit ships `liblivekit_ffi.so` / `RustLiveKitFFI.framework` beside WebRTC, so Stream's native libraries are smaller on Android (13.46 MB vs 14.04 MB), iOS (12.97 MB vs 14.32 MB), and Flutter (13.55 MB vs 14.96 MB). On React Native, LiveKit uses `livekit-client` in JS without Rust FFI.
3. **How much the full `StreamAgents` layer adds on top of `StreamVideo` depends on tree-shaking:** On **iOS**, `StreamAgents` adds `+7.60 MB` install (`+2.77 MB` `.ipa`) over `StreamVideo` alone because `Package.swift` links `StreamChat` and `StreamChatAI` into the single `StreamAgents` product. On **Android**, R8 trims unused classes so `stream-agents-android-core` adds `+1.17 MB` APK (`+1.03 MB` gzip-9). On **Flutter**, Dart AOT tree-shaking drops unused chat/UI code so `stream_agents` adds only `+0.33 MB` install (`+0.10 MB` gzip-9), putting LiveKit (`+8.17 MB`) and Stream Agents (`+8.31 MB`) within 0.14 MB on download size. On **React Native**, `@stream-io/stream-agents` is pure TypeScript with optional peer deps and adds just `+42.4 KB` gzipped (`+136.6 KB` minified).
4. **Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`.

## Environment & reproducibility

- **Host:** `Darwin 27.2.0 (arm64)`
- **iOS:** `Xcode 27.2 / Build version 27B52`
- **Android:** `AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24` (`openjdk version "25.0.4.1" 2026-08-18`)
- **Flutter:** `ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)`
- **React Native JS:** `Node v24.11.1` + `esbuild 0.25.5`
- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)
