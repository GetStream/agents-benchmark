# iOS Build Time Benchmark, 2026-12-30

Measures SwiftPM cold resolution/fetch time, clean Release device archive time (`iphoneos`, `arm64`), clean Debug simulator build time (`iphonesimulator`, `arm64`), and incremental Debug simulator rebuild time (1-line edit to `VoiceClient.swift`) across the same minimal SwiftUI targets used in the SDK size benchmark.

All phases ran in **interleaved waves** (3× for clean/incremental builds, 3× for cold SPM resolve) with temporary build artifacts under `/tmp` (outside Spotlight indexing). Tables report **median** (min–max).

Cold SPM resolve for `stream-agents-piccolo` and `stream-agents` was re-run at 13:34 with the same empty-cache methodology. Those two rows, SourcePackages sizes, and cold CI totals use the rerun. Baseline, Stream Video, and LiveKit resolve figures are from the morning run. The rerun stored smaller git repositories (Piccolo 6.01 MB vs 49.43 MB; WebRTC 43.95 MB vs 87.37 MB) while checkouts and binary artifacts stayed the same.

Host load was uneven: the morning resolve and Release waves ran around load 12–16, later Release and Debug waves overlapped other compiles (1-minute load climbed above 80), and the Agents resolve rerun ran around load 33–48. Medians remain the reported figures.

## Summary

| Variant | Package / version | Cold SPM resolve | SourcePackages size | Clean Release archive | Cold CI total (resolve + archive) | Clean Debug sim | Incremental Debug sim |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `baseline` | `Empty SwiftUI App` | **2.01s** (1.48–2.26s) | 0.00 MB | **9.54s** (5.79–15.40s) | **11.56s** | **13.35s** (11.60–15.16s) | **3.47s** (2.55–3.54s) |
| `stream-agents-piccolo` | `GetStream/stream-agents-swift 0.9.5 (StreamAgentsPiccolo / PiccoloRTC 2.1.4)` | **6.00s** (5.60–9.59s) | 16.87 MB | **45.49s** (39.48–69.44s) | **51.49s** | **35.25s** (33.60–40.29s) | **6.93s** (5.10–7.73s) |
| `stream-agents` | `GetStream/stream-agents-swift 0.9.5 (StreamAgentsVoice / WebRTC)` | **27.10s** (26.74–27.54s) | 193.06 MB | **45.39s** (41.24–77.72s) | **72.49s** | **41.98s** (38.24–50.60s) | **6.77s** (6.32–7.23s) |
| `stream-video` | `GetStream/stream-video-swift 1.58.0 (StreamVideo)` | **95.59s** (94.00–137.48s) | 693.15 MB | **91.35s** (85.02–107.51s) | **186.94s** | **65.99s** (53.98–86.94s) | **7.80s** (6.36–18.64s) |
| `livekit` | `livekit/client-sdk-swift 2.21.0 (LiveKit)` | **263.25s** (237.05–323.88s) | 2597.98 MB | **65.88s** (58.68–103.30s) | **329.13s** | **37.41s** (26.14–43.42s) | **5.30s** (5.26–8.30s) |

## Clean Debug build breakdown & SourcePackages disk footprint (median cumulative task time)

| Variant | `SwiftCompile` | `SwiftEmitModule` | `Ld` (clean) | `Ld` (incr) | `GenerateDSYMFile` (incr) | SourcePackages (checkouts / artifacts / repos) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `baseline` | 8.41s | 0.17s | 0.53s | 0.32s | 0.08s | 0.00 MB / 0.00 MB / 0.00 MB |
| `stream-agents-piccolo` | 144.23s | 11.53s | 1.06s | 0.57s | 0.72s | 9.42 MB / 1.44 MB / 6.01 MB |
| `stream-agents` | 186.68s | 9.13s | 1.65s | 0.67s | 0.59s | 9.21 MB / 139.89 MB / 43.95 MB |
| `stream-video` | 371.66s | 18.54s | 1.93s | 0.57s | 1.47s | 88.83 MB / 106.97 MB / 497.35 MB |
| `livekit` | 158.13s | 12.55s | 1.84s | 0.51s | 0.98s | 29.36 MB / 2549.22 MB / 19.40 MB |

_Note: `-showBuildTimingSummary` (emitted by `xcodebuild build`) reports cumulative CPU task seconds across parallel build tasks, so `SwiftCompile` can exceed wall-clock build time._

## Piccolo vs. WebRTC (`stream-agents-swift` 0.9.5)

- **Cold SPM resolve & download:** Piccolo takes **6.00s** (16.87 MB fetched) vs. WebRTC (audio-only) **27.10s** (193.06 MB fetched) — **4.52× faster** (21.10s saved, 176.19 MB less on disk).
- **Clean Release archive (`arm64`):** Piccolo takes **45.49s** vs. WebRTC **45.39s** (+0.10s).
- **Cold CI total (resolve + clean Release archive):** Piccolo takes **51.49s** vs. WebRTC **72.49s** (-21.00s, **1.41×**).
- **Clean Debug simulator build:** Piccolo takes **35.25s** vs. WebRTC **41.98s** (-6.73s).
- **Incremental Debug rebuild (1-line edit):** Piccolo takes **6.93s** vs. WebRTC **6.77s** (+0.15s).

## Environment & reproducibility

- **Host:** `Darwin 25.6.0 (arm64)`
- **Hardware:** `Apple M2 Max (12 cores, 32 GB RAM)`
- **Xcode:** `Xcode 27.3 / Build version 27C47`
- **Swift:** `swift-driver version: 1.168.6 Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 clang-2100.5.3.3)`
- **Reproduce:** `python3 sdk-size/ios/bench-build-time.py --date 2026-12-30 --runs 3 --resolve-runs 3`
