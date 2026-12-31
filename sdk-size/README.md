# SDK size

Measures the binary size impact of adding Voice-AI-capable SDKs from **Stream** and **LiveKit** on four mobile platforms:

1. **Android (Kotlin)** — five flavors of the same minimal `Activity`, compiled with AGP 9.4.1, R8 (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` + universal). Android also builds `stream-agents-piccolo` for the PiccoloRTC transport.
2. **iOS (Swift)** — the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos -configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM). iOS also builds `stream-agents-piccolo` for the PiccoloRTC transport.
3. **Flutter (Dart)** — four apps generated from the same `flutter create` template in `ghcr.io/cirruslabs/flutter:3.44.0`, built with `flutter build apk --release --split-per-abi --target-platform android-arm64`.
4. **React Native** — minified, tree-shaken JavaScript bundles (`esbuild`), Android `arm64-v8a` release APKs with each package's exact native Maven dependencies + embedded JS bundle, and the `ios-arm64` device slice of each package's pinned WebRTC XCFramework.

## Variants

Every platform builds four variants from an identical baseline app (React Native builds a fifth, `stream-agents-voice`; Android and iOS build a fifth, `stream-agents-piccolo`). Each SDK variant wires real voice-session entry points (create client, connect/join call, enable microphone, leave/disconnect) so R8, `ld`, Dart AOT, and esbuild retain the real SDK code an app ships rather than dead-stripping it.

| Variant | What it includes |
| --- | --- |
| `baseline` | Minimal empty app with no voice SDK |
| `livekit` | LiveKit's client SDK (`livekit-android`, `LiveKit`, `livekit_client`, `@livekit/react-native` + `livekit-client`) |
| `stream-video` | Stream Video RTC SDK (`stream-video-android-core`, `StreamVideo`, `stream_video_flutter`, `@stream-io/video-react-native-sdk`) — closest structural peer to LiveKit's RTC SDK |
| `stream-agents` | Stream's voice-capable Agents SDK (`stream-agents-android-voice` + `stream-agents-android-voice-webrtc`, `StreamAgentsVoice`, `stream_agents`, `@stream-io/stream-agents` `/video` + `@stream-io/video-react-native-sdk`) — includes agent session socket, tool calling, and Stream WebRTC (audio-only on Android and iOS) |
| `stream-agents-piccolo` | Android and iOS: `stream-agents-android-voice` + `stream-agents-android-voice-piccolo`, and Stream Agents Swift with the `Piccolo` trait (`StreamAgentsCore` + `StreamAgentsPiccolo`), joining the same voice call over PiccoloRTC instead of WebRTC |
| `stream-agents-voice` | React Native only: voice without the Stream Video SDK (`@stream-io/stream-agents` `/voice` + `@stream-io/stream-agents-react-native` `/voice` + `@stream-io/react-native-webrtc-audio-only`), installed apart in `react-native/js-voice/` because the audio-only and full WebRTC packages cannot be installed together |

## Running it

```bash
./run.sh                # build all 4 platforms and write reports/<date>/
./run.sh android        # Android (Kotlin) only
./run.sh ios            # iOS (Swift) only (requires macOS + Xcode + xcodegen)
./run.sh flutter        # Flutter (Dart) only (runs in Docker)
./run.sh react-native   # React Native only
./run.sh measure        # re-measure already-built artifacts and regenerate the report
```

Reports and raw JSON measurements live in `reports/`.
