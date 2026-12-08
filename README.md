# Agents benchmarks

The following benchmarks are open source and tracked here for Stream agents

1. Chat latency. How fast does the agent respond in a chat/text only use case
2. Voice latency. How fast is time to first byte, how fast is average voice/video latency
3. Concurrency. How many concurrent voice agents can run on a hosted server
4. Agentic build speed. How good are the skills/ how fast can you build customer support chat on iOS/Android
5. SDK size for voice AI on Kotlin, Swift etc. 
6. Voice quality bench. Link to external benchmarks on voice quality

This is a work in progress. Not finished yet. 

## Chat Latency

Measures latency a modern but fast LLM. Currently we measure with GPT-6 Luna.

Vendors: Eve/Langchain/Stream Agents
Scenario: Usage from US-east, US-west and EU

## Voice Latency

Measures time to first audio and average RTC (audio/video) latency.

Vendors: Livekit/Stream Agents
Scenario: Usage from US-east, US-west and EU

Latest run (`us-east4` server, 96 voice calls & 420 RTC probes, 0 errors): Stream Agents was 281–481 ms faster than LiveKit on TTFA p50 across all three regions (`1638–1778 ms` vs `1919–2139 ms`) and faster on audio RTC latency in all three regions (`3.4–10.4 ms` vs `5.2–11.7 ms` RTT avg), while video RTC was close (`10.5–16.9 ms` vs `9.7–16.9 ms` RTT avg). Full details: [2026-12-08 us-east4 report](voice-latency/reports/2026-12-08-us-east4/REPORT.md) · [benchmark setup](voice-latency/).

## Concurrency for Voice

See how many concurrent voice agents can run on a single Google Cloud server. 

Vendors: Stream Agents only

## Agentic Build Speed

Build a Kitebase customer support app (Go backend, React web app, and SwiftUI iOS app matching `build-speed/DESIGN.md`) using Gemini 4 Neon High in headless Cursor. Measure how long it takes before the app passes backend, Playwright (React), and XCUITest (iOS) checks.

Latest results (Dec 8, 2026 — 3 waves, 9/9 passed): **Vercel eve 14.8 min**, **LangChain 14.9 min**, **Stream Agents 38.7 min** median. See [Build speed](#build-speed) below for the full report and videos.

## SDK size

SDK size for voice AI capable usage on Android, iOS, Flutter and RN.

Vendors: Stream, Livekit

**Recap (2026-12-08, `arm64` delta over baseline):** WebRTC accounts for 65%–90% of the footprint on every platform (12–14 MB uncompressed `arm64`). Download sizes are closely matched between LiveKit and Stream Video RTC on Android (+7.51 MB vs +8.24 MB), iOS (+8.49 MB vs +9.04 MB), Flutter (+8.17 MB vs +8.21 MB), and React Native (+6.32 MB vs +7.05 MB). Stream's native libraries are smaller on Android, iOS, and Flutter because LiveKit also ships a Rust FFI binary; adding the full Stream Agents layer (chat/AI UI + agent session) adds +0.10 MB download on Flutter, +42 KB gzipped JS on React Native, +1.03 MB on Android, and +2.77 MB on iOS. See [full results](sdk-size/reports/2026-12-08/REPORT.md).

## Voice Quality Bench

External benchmarks for voice AI. 


Three reproducible benchmarks of agent frameworks: LangChain, Stream Agents and Vercel eve. Each one gives every framework the same task, model and data, reports every run (failed ones included), and records the commits and commands it used.

| Benchmark | What it measures | Status |
| --- | --- | --- |
| [Chat latency](chat-latency/) | Time to first token (TTFT) and total time of a chat turn, p50/p95, for all three | [2026-12-08 us-east4 report](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md) ([2026-12-03 eu-south1](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)) |
| [Voice latency](voice-latency/) | Voice agent time to first audio (TTFA) and RTC audio/video SFU latency for Stream Agents and LiveKit across US-East, US-West, and EU | [2026-12-08 us-east4 report](voice-latency/reports/2026-12-08-us-east4/REPORT.md) |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents one node holds, Stream Agents only | Not validated: [2026-12-03 report](voice-concurrency/reports/2026-12-03-single-node/REPORT.md) |
| [Build speed](build-speed/) | Minutes for a coding agent to build the same support agent with each framework until acceptance passes | [2026-12-08 Gemini 4 Neon report](build-speed/REPORT.md) |
| [SDK size](sdk-size/) | Voice-AI SDK binary size delta (`arm64`) on Android, iOS, Flutter and React Native, Stream vs LiveKit | [2026-12-08 report](sdk-size/reports/2026-12-08/REPORT.md) |

## Chat latency

One GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) serves all three agents; clients in GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands) send 45 measured requests per framework, each a new conversation. All three call OpenAI `gpt-6-luna` at temperature 0, 512 output tokens and reasoning effort none. Full report: [2026-12-08-gpt-6-luna-us-east4](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md) (previous EU server run: [2026-12-03-gpt-6-luna](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)).

| Region | Framework | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Answer check |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| us-west2 | LangChain | 1590 ms | 4005 ms | 2017 ms | 4765 ms | 45/45 |
| us-west2 | Stream | 1973 ms | 4273 ms | 2240 ms | 4633 ms | 43/45 |
| us-west2 | eve | 2420 ms | 7005 ms | 2693 ms | 7459 ms | 43/45 |
| europe-west4 | LangChain | 1841 ms | 4135 ms | 2174 ms | 4906 ms | 44/45 |
| europe-west4 | eve | 2384 ms | 4647 ms | 2596 ms | 5228 ms | 45/45 |
| europe-west4 | Stream | 2684 ms | 8681 ms | 2902 ms | 8872 ms | 43/45 |

Baselines: client-to-VM RTT is about 61 ms from `us-west2` and 88.5 ms from `europe-west4`. The model alone, streamed from the `us-east4` VM with no tools, has TTFT p50 521 ms (p95 728 ms). Every answer takes at least two model calls (choose a tool, then answer), so about 1.05 s plus one RTT is the floor.

The answer check is a sanity check, not a quality score. 6 of the 7 misses across 270 measured requests are `s03` (duplicate charge refund); the remaining miss is one Stream `s01` reply that omitted "5–10 business days".

Caveat: Stream's router uses OpenAI's Responses API and raises reasoning effort to `low` on the turn that answers a tool result, at the default temperature, while LangChain and eve stay on Chat Completions at `none`. Router timing logs show Turbopuffer lookup in `gcp-us-east4` took 16 ms p50 and `load_skill` took 0 ms, while OpenAI's Responses API call at `effort=low` spiked from 476 ms TTFT p50 (`us-west2`) to 1468 ms p50 / 7739 ms p95 (`europe-west4`).

Reproduce: the `infra/` scripts in [chat-latency/README.md](chat-latency/README.md#running-it) create the VM and clients, run the benchmark and write `reports/<date>/`.

## Voice latency

One GCP VM in `us-east4` (`c3d-standard-8`, 8 vCPU / 32 GB) hosts both the Stream Agents router and the LiveKit Agents worker (`livekit-agents==1.7.0`), connected to Stream Video Edge and LiveKit Cloud (`US East B`). Clients in GCP `us-east4` (Northern Virginia), `us-west2` (Los Angeles), and `europe-west4` (Netherlands) run 16 measured interleaved calls per vendor (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM, `inworld/inworld-tts-2-flash` TTS) plus 35 measured same-host Opus audio and 640×360 VP8 video SFU probes per media type. Full report: [2026-12-08-us-east4](voice-latency/reports/2026-12-08-us-east4/REPORT.md).

**Voice Agent TTFA** (0 errors, 96/96 answer check passed):

| Region | Vendor | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| us-east4 | Stream | 1778 ms | 2053 ms | 4559 ms | 6619 ms | 1175 ms |
| us-east4 | LiveKit | 2077 ms | 2113 ms | 2616 ms | 7417 ms | 722 ms |
| us-west2 | Stream | 1638 ms | 1770 ms | 2838 ms | 6380 ms | 1639 ms |
| us-west2 | LiveKit | 1919 ms | 2060 ms | 2861 ms | 7439 ms | 1067 ms |
| europe-west4 | Stream | 1658 ms | 1830 ms | 2899 ms | 6598 ms | 1667 ms |
| europe-west4 | LiveKit | 2139 ms | 2134 ms | 2496 ms | 6837 ms | 1197 ms |

**RTC Media Latency** (Sender → Cloud SFU → Receiver, same region, 35 probes each, 0 errors):

| Region | Media | Stream RTT avg (1-way) | LiveKit RTT avg (1-way) |
| --- | --- | ---: | ---: |
| us-east4 | audio | 3.4 ms (1.7 ms) | 5.2 ms (2.6 ms) |
| us-east4 | video | 10.5 ms (5.2 ms) | 9.7 ms (4.9 ms) |
| us-west2 | audio | 8.8 ms (4.4 ms) | 10.8 ms (5.4 ms) |
| us-west2 | video | 13.7 ms (6.8 ms) | 15.7 ms (7.9 ms) |
| europe-west4 | audio | 10.4 ms (5.2 ms) | 11.7 ms (5.9 ms) |
| europe-west4 | video | 16.9 ms (8.5 ms) | 16.9 ms (8.4 ms) |

Reproduce: the `infra/` scripts in [voice-latency/README.md](voice-latency/README.md) create the server and client VMs, run both suites, and write `reports/<date>/`.

## Voice concurrency

**Not validated.** One clean ramp held 256 mocked voice agents (mock STT, LLM and TTS) on one router pod alone on an n4a-standard-4 GKE node (about $112/month). The second ramp held 0 because of a router bug: after a dropped reply, the agent stays "speaking" and answers nothing more. A fix is in progress and both ramps will be rerun. Report: [2026-12-03-single-node](voice-concurrency/reports/2026-12-03-single-node/REPORT.md).

| Ramp | Agents held | Reply p95 at 256 | Router CPU at 256 |
| --- | ---: | ---: | ---: |
| 1 | 256 | 1860 ms | 2.61 of 3.92 |
| 2 | 0 (router bug) | n/a | n/a |

| Cost at 256 agents | Per 1,000 voice-minutes |
| --- | ---: |
| Router node only | $0.010 |
| Including CloudSQL and Valkey | $0.018 |

At 512 agents the router pod and the 1-vCPU CloudSQL instance both saturated. 256 per node matches October's result of 512 agents on two nodes.

Reproduce: `run.sh` in [voice-concurrency/README.md](voice-concurrency/README.md) runs the ramps from Vision-Agents' `performance_benchmark/` at a pinned commit.

## Build speed

Gemini 4 Neon High (`gemini-4-neon-high`) in headless `cursor-agent`, with no human help and a 3-hour cap, built the Kitebase support agent (Go backend, React web app and native SwiftUI iOS app matching [build-speed/DESIGN.md](build-speed/DESIGN.md) and the visual mockups in `build-speed/design/`) with each framework until `acceptance/run.sh` passed (22 held-out backend questions, 3 Playwright web questions and 3 XCUITest iOS questions). Three waves of one run per framework in parallel ran on Dec 8, 2026. Full report: [build-speed/REPORT.md](build-speed/REPORT.md).

| Framework | Build minutes (median) | Spread (min to max) | Passed | Attempts to pass |
| --- | ---: | --- | ---: | --- |
| Vercel eve | **14.8** | 14.0 to 23.5 | 3 of 3 | 1, 1, 2 |
| LangChain | **14.9** | 13.0 to 21.3 | 3 of 3 | 2, 1, 1 |
| Stream Agents | **38.7** | 30.6 to 42.1 | 3 of 3 | 2, 3, 6 |

| Run | Pass | Build min | Wall min | Acceptance attempts (failed phases) | Tool calls | Output tokens | Cache-read tokens |
| --- | --- | ---: | ---: | --- | ---: | ---: | ---: |
| eve-1 | yes | 14.0 | 14.4 | 1: pass | 109 | 53,401 | 4.54M |
| eve-2 | yes | 14.8 | 15.1 | 1: pass | 137 | 60,074 | 4.10M |
| eve-3 | yes | 23.5 | 24.0 | 2: web, pass | 123 | 62,896 | 5.68M |
| langchain-1 | yes | 21.3 | 21.7 | 2: web, pass | 88 | 59,224 | 3.68M |
| langchain-2 | yes | 13.0 | 13.3 | 1: pass | 93 | 48,704 | 1.84M |
| langchain-3 | yes | 14.9 | 15.2 | 1: pass | 110 | 52,380 | 2.13M |
| stream-1 | yes | 42.1 | 42.6 | 2: backend+web, pass | 196 | 92,215 | 10.70M |
| stream-2 | yes | 30.6 | 31.2 | 3: backend+web, backend, pass | 173 | 80,094 | 9.73M |
| stream-3 | yes | 38.7 | 39.2 | 6: backend (×5), pass | 192 | 95,743 | 10.97M |

Key findings:

- **100% pass rate & clean audit:** All 9 runs passed with zero timeouts, zero harness interruptions, zero held-out reads, and zero paths outside the build directory.
- **Vercel eve & LangChain (~15 min median):** Both passed all 22 backend checks and all 3 iOS checks on attempt 1 in all 3 runs (`eve ^1.10.0` behind Go; Python `langchain` `create_agent` + `langchain-openai` behind Go). Their only retries (`eve-3`, `langchain-1`) were caused by a hand-rolled React Markdown regex bug when implementing `DESIGN.md`, not framework issues. LangChain also used the fewest tokens (`1.84M–3.68M` cache reads).
- **Stream Agents (38.7 min median):** Used Stream's Go SDK (`sdks/go v0.6.0`) directly without a Python/Node sidecar and passed iOS on attempt 1 in every run, but lost most of its time to backend retries: all 3 runs hit Stream's undocumented router tool-ID guard on `t03`/`t04` (solved across all 3 runs by renaming `order_id` to `order_number`), `stream-2` and `stream-3` retried on the `s03` refund skill, and `stream-1` hit default-endpoint `context deadline exceeded` timeouts (`accelerate.gcp.stream-io-api.com`). `stream-1` and `stream-2` also hit the same React Markdown regex bug on web attempt 1.
- **Design & videos:** All three median runs (`stream-3`, `langchain-3`, `eve-2`) faithfully matched `DESIGN.md` and `design/*.png` on both React and SwiftUI iOS. Side-by-side recordings are in [build-speed/videos/web-side-by-side.mp4](build-speed/videos/web-side-by-side.mp4) and [build-speed/videos/ios-side-by-side.mp4](build-speed/videos/ios-side-by-side.mp4).

Reproduce: `setup.sh` once, then `MODEL=gemini-4-neon-high ./run-all.sh 1 3` and `./record.sh`, as in [build-speed/README.md](build-speed/README.md).

## SDK size results

Delta over an identical minimal release baseline app on `arm64` (R8-minified APK on Android/Flutter/RN, `xcodebuild archive` `arm64` `.app`/`.ipa` on iOS). Full report and native library breakdowns: [2026-12-08](sdk-size/reports/2026-12-08/REPORT.md).

| Platform | LiveKit (install / download) | Stream Video RTC (install / download) | Stream Agents (install / download) |
| --- | ---: | ---: | ---: |
| Android (Kotlin, arm64) | +14.88 MB / +7.51 MB | +15.70 MB / +8.24 MB | +16.87 MB / +9.28 MB |
| iOS (Swift, arm64) | +19.25 MB / +8.49 MB | +21.31 MB / +9.04 MB | +28.91 MB / +11.81 MB |
| Flutter (Android arm64) | +17.10 MB / +8.17 MB | +17.59 MB / +8.21 MB | +17.91 MB / +8.31 MB |
| React Native (Android arm64 + JS) | +12.71 MB / +6.32 MB | +14.83 MB / +7.05 MB | +14.87 MB / +7.09 MB |

Reproduce: `./run.sh` in [sdk-size/README.md](sdk-size/README.md#running-it) builds all four platforms and writes `reports/<date>/`.

## Layout

- `shared/knowledge/`: support corpus for Kitebase, a fictional docs SaaS that also sells an e-ink tablet.
- `shared/skills/`: two skills as plain markdown, refund policy and escalation.
- `shared/fixtures/`: order data behind the `get_order_status(order_id)` tool.
- `shared/questions.yaml`: held-out test questions. Test-only: it never goes into an agent's prompt, knowledge base or working directory.
- `build-speed/`, `chat-latency/`, `sdk-size/`, `voice-concurrency/`, `voice-latency/`: one folder per benchmark.
