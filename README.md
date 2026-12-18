# Agents benchmarks

The following benchmarks are open source and tracked here for Stream agents:

1. Chat latency. How fast does the agent respond in a chat/text only use case
2. Voice latency. How long does RTC setup take, how fast does audio travel, and when do you hear the agent's reply?
3. Concurrency. How many concurrent voice agents can run on a hosted server
4. Agentic build speed. How long does a coding agent take to build a Go backend and customer support chat for web and iOS?
5. SDK size for voice AI on Kotlin, Swift, Flutter and React Native
6. Knowledge / RAG. Retrieval quality, end-to-end answer accuracy, latency and cost across chunking and search strategies
7. Voice quality bench. Link to external benchmarks on voice quality

## Overview

Reproducible benchmarks comparing agent frameworks (Stream Agents, LangChain, Vercel eve, and LiveKit). Each benchmark gives every framework the same task, model and data, reports every run (failed ones included), and records the commits and commands used.

| Benchmark | What it measures | Latest report |
| --- | --- | --- |
| [Chat latency](chat-latency/) | Time to first token (TTFT) and total time of a chat turn, p50/p95, for Stream, LangChain and eve | [2026-12-17 us-east4 report](chat-latency/reports/2026-12-17-gpt-6-luna-us-east4/REPORT.md) ([2026-12-08](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md), [2026-12-03](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)) |
| [Voice latency](voice-latency/) | RTC setup, audio/video RTT and voice agent TTFA across US East, US West and Europe (Stream vs LiveKit) | [2026-12-17 Stream vs LiveKit](voice-latency/reports/2026-12-17-us-east4/REPORT.md) ([2026-12-15 FastJoin](voice-latency/reports/2026-12-15-rtc-stream-fastjoin/REPORT.md), [2026-12-08](voice-latency/reports/2026-12-08-us-east4/REPORT.md)) |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents one `n4a-standard-4` node holds, Stream Agents only | [2026-12-17 report](voice-concurrency/reports/2026-12-17-single-node/REPORT.md) ([2026-12-03](voice-concurrency/reports/2026-12-03-single-node/REPORT.md)) |
| [Build speed](build-speed/) | Minutes for a coding agent to build the same support agent with each framework until acceptance passes | [2026-12-17 wave 13 and earlier runs](build-speed/REPORT.md) |
| [SDK size](sdk-size/) | Voice-AI SDK binary size delta (`arm64`) on Android, iOS, Flutter and React Native, Stream vs LiveKit | [2026-12-18 Android + React Native report](sdk-size/reports/2026-12-18/REPORT.md), [2026-12-17 report](sdk-size/reports/2026-12-17/REPORT.md) ([2026-12-08](sdk-size/reports/2026-12-08/REPORT.md)) |
| [Knowledge / RAG](knowledge/) | Chunking, direct retrieval, end-to-end RAG accuracy, latency and cost on Turbopuffer | [2026-12-17 report](knowledge/reports/2026-12-17/REPORT.md) ([2026-12-09](knowledge/reports/2026-12-09/REPORT.md)) |

## Chat latency

One GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) serves all three agents; clients in GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands) send 45 measured requests per framework, each a new conversation. All three call OpenAI `gpt-6-luna` at temperature 0, 512 output tokens and reasoning effort none. Full report: [2026-12-17-gpt-6-luna-us-east4](chat-latency/reports/2026-12-17-gpt-6-luna-us-east4/REPORT.md) (previous runs: [2026-12-08](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md), [2026-12-03](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)).

**December 17, 2026:** **Stream Agents was fastest on both TTFT p50 and Total p50 in both regions** (`1855 ms` / `2253 ms` in `us-west2`, `2204 ms` / `2476 ms` in `europe-west4`) with 0 errors.

| Region | Framework | Errors | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Answer check |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | **Stream** | 0 | **1855 ms** | 6410 ms | **2253 ms** | 6634 ms | 43/45 |
| us-west2 | LangChain | 0 | 2032 ms | **5427 ms** | 2479 ms | **5724 ms** | 45/45 |
| us-west2 | eve | 4 | 27750 ms | 47209 ms | 28049 ms | 47814 ms | 40/41 |
| europe-west4 | **Stream** | 0 | **2204 ms** | 7413 ms | **2476 ms** | 7983 ms | 44/45 |
| europe-west4 | eve | 0 | 2725 ms | **6257 ms** | 3004 ms | **6781 ms** | 45/45 |
| europe-west4 | LangChain | 0 | 3783 ms | 8533 ms | 4033 ms | 8830 ms | 43/45 |

Baselines: client-to-VM RTT was 62.1–62.9 ms from `us-west2` and 88.5–88.7 ms from `europe-west4`. The model alone, streamed from the `us-east4` VM with no tools, had TTFT p50 **646 ms** (p95 947 ms) and Total p50 **933 ms** (p95 1440 ms). Upstream OpenAI latency variance was elevated during the `us-west2` window, where `eve` stalled to 27.75 s p50 and hit 4 empty-stream errors before recovering to 2725 ms p50 (0 errors, 45/45) in `europe-west4`.

Reproduce: the `infra/` scripts in [chat-latency/README.md](chat-latency/README.md#running-it) create the VM and clients, run the benchmark and write `reports/<date>/`.

## Voice latency

### December 17, 2026: Stream Agents (FastJoin) vs LiveKit Agents

One GCP VM in `us-east4` (`c3d-standard-8`, 8 vCPU / 32 GB) hosts both the Stream Agents router (`0dbe921b4`, FastJoin enabled) and the LiveKit Agents worker (`livekit-agents==1.7.0`), connected to Stream Video Edge and LiveKit Cloud (`US East B`). Clients in GCP `us-east4` (Northern Virginia), `us-west2` (Los Angeles), and `europe-west4` (Netherlands) run 16 measured interleaved calls per vendor (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM, `inworld/inworld-tts-2-flash` TTS) plus 35 measured same-host Opus audio and 640×360 VP8 video SFU probes per media type. Full report: [2026-12-17-us-east4](voice-latency/reports/2026-12-17-us-east4/REPORT.md).

- **FastJoin flipped setup time in Stream's favor everywhere:** Stream beat LiveKit on Voice Agent Setup p50 in all three regions (`566–1059 ms` vs `712–1171 ms`) and on RTC Join + Subscribe by **25–57%** (`354–932 ms` vs `821–1344 ms`).
- **Audio & Video RTC:** Stream delivered lower average audio RTT in all three regions (`2.5–11.3 ms` vs `5.7–12.0 ms`) and lower video RTT in `us-east4` and `us-west2` (`8.6–14.6 ms` vs `10.7–16.6 ms`).
- **Voice Agent TTFA:** LiveKit held flat at `1922–2079 ms` p50 across all three regions; Stream trailed at `2059 ms` (`europe-west4`), `2358 ms` (`us-east4`), and `3919 ms` (`us-west2`), with tail spikes during the same upstream OpenAI latency window as the chat run. All 96 measured voice calls and 420 RTC probes succeeded with 0 errors and 96/96 answer checks passed.

**Voice Agent TTFA** (0 errors, 96/96 answer check passed):

| Region | Vendor | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| us-east4 | LiveKit | **2079 ms** | **2114 ms** | **3140 ms** | **7499 ms** | 712 ms |
| us-east4 | Stream | 2358 ms | 3206 ms | 7400 ms | 7798 ms | **566 ms** |
| us-west2 | LiveKit | **1922 ms** | **2012 ms** | **2702 ms** | **6601 ms** | 1171 ms |
| us-west2 | Stream | 3919 ms | 5020 ms | 11219 ms | 10639 ms | **1034 ms** |
| europe-west4 | LiveKit | **1938 ms** | **2096 ms** | **2757 ms** | 6895 ms | 1159 ms |
| europe-west4 | Stream | 2059 ms | 2234 ms | 3158 ms | **6559 ms** | **1059 ms** |

**RTC Media Latency & Setup** (Sender → Cloud SFU → Receiver, same region, 35 probes each, 0 errors):

| Region | Media | Stream RTT avg (1-way) | LiveKit RTT avg (1-way) | Stream Join+Sub | LiveKit Join+Sub |
| --- | --- | ---: | ---: | ---: | ---: |
| us-east4 | audio | **2.5 ms (1.3 ms)** | 5.7 ms (2.9 ms) | **354 ms** | 821 ms |
| us-east4 | video | **8.6 ms (4.3 ms)** | 10.7 ms (5.3 ms) | **354 ms** | 821 ms |
| us-west2 | audio | **9.4 ms (4.7 ms)** | 11.5 ms (5.8 ms) | **932 ms** | 1240 ms |
| us-west2 | video | **14.6 ms (7.3 ms)** | 16.6 ms (8.3 ms) | **932 ms** | 1240 ms |
| europe-west4 | audio | **11.3 ms (5.6 ms)** | 12.0 ms (6.0 ms) | **642 ms** | 1344 ms |
| europe-west4 | video | 17.9 ms (8.9 ms) | **17.3 ms (8.7 ms)** | **642 ms** | 1344 ms |

Earlier runs: [December 15 FastJoin vs legacy RTC](voice-latency/reports/2026-12-15-rtc-stream-fastjoin/REPORT.md) (FastJoin cut setup p50 by 36–55% vs legacy join) and [December 8 Stream vs LiveKit](voice-latency/reports/2026-12-08-us-east4/REPORT.md) (Stream 281–481 ms faster on TTFA p50 across all three regions).

Reproduce: the `infra/` scripts in [voice-latency/README.md](voice-latency/README.md) create the server and client VMs, run both suites, and write `reports/<date>/`.

## Voice concurrency

**December 17, 2026 — Validated lower-of-two ceiling: 128 agents (256 on a fresh router pod).** Two consecutive ramps (`1..512`, 120 s hold per step) ran against one `accelerate:v0.1.36` router pod on an `n4a-standard-4` GKE node (~`$112/month`) with mocked STT/LLM/TTS and `limits.max_concurrent: 0`. The December 3 stuck-speaking bug did not recur (`10/10` at 1 agent in both ramps). Full report: [2026-12-17-single-node](voice-concurrency/reports/2026-12-17-single-node/REPORT.md) (earlier run: [2026-12-03](voice-concurrency/reports/2026-12-03-single-node/REPORT.md)).

| Ramp | Agents held | Reply p50 / p95 at held step | Router CPU at held step |
| --- | ---: | ---: | ---: |
| 1 (fresh pod) | **256** | 1660 ms / 2380 ms | 3.32 of 3.92 |
| 2 (60 s after 512 overload) | **128** | 1680 ms / 2740 ms | 3.55 of 3.92 |

| Cost | Validated ceiling (128 agents) | Fresh pod (256 agents) |
| --- | ---: | ---: |
| Router node only (per 1,000 voice-minutes) | **$0.020** | **$0.010** |
| Including CloudSQL and Valkey (per 1,000 voice-minutes) | **$0.036** | **$0.018** |

Up to 128 agents in Ramp 1, reply latency stayed flat at `1480–1500 ms` (~260 ms faster than Dec 3). Ramp 2 held 128 rather than 256 because router CPU (`~0.59` idle baseline) and RAM (`~835 Mi`) stayed elevated after Ramp 1's 512-agent overload.

Reproduce: `run.sh` in [voice-concurrency/README.md](voice-concurrency/README.md) runs the ramps from Vision-Agents' `performance_benchmark/` at a pinned commit.

## Build speed

Gemini 4 Neon High (`gemini-4-neon-high`) in headless `cursor-agent` builds the same Kitebase support app with each framework, without human help and with a 3-hour cap. Build time runs from the agent's start until the first `acceptance/run.sh` pass across the Go backend, React web app and SwiftUI iOS app. Wall time continues until the agent exits. See the [design spec](build-speed/DESIGN.md) and [full report](build-speed/REPORT.md).

### Dec 17, 2026 — Parallel rerun (wave 13)

All three builds passed using the default `stable` Stream CLI (`1.25.2`), with real RAG retrieval, progressive skill loading, and explicit Markdown checks on Web and iOS, and zero audit flags. Both **LangChain** and **Stream Agents** passed all three acceptance phases on attempt 1.

| Framework | Build min | Wall min | First test (min) | Attempts | Tool calls | Acceptance history |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| [LangChain](build-speed/runs/langchain-13/timing.json) | **18.5** | 19.0 | 15.3 | 1 | 93 | Passed all 3 phases on attempt 1 |
| [Stream Agents](build-speed/runs/stream-13/timing.json) | **19.7** | 20.3 | 15.1 | 1 | 127 | Passed all 3 phases on attempt 1 |
| [Vercel eve](build-speed/runs/eve-13/timing.json) | **31.4** | 31.9 | 14.0 | 3 | 138 | Web failed, backend failed, then passed |

Earlier parallel waves (full tables in [build-speed/REPORT.md](build-speed/REPORT.md)):

- **Dec 15, 2026 (wave 12, RAG + skills):** LangChain **15.8 min**, Stream Agents **16.9 min**, Vercel eve **32.0 min**.
- **Dec 9, 2026 (wave 9, RAG + skills):** Vercel eve **36.8 min**, Stream Agents **50.1 min** (solo Stream runs `22.6–28.0 min`), LangChain **60.1 min**.
- **Dec 8, 2026 (waves 1–3 medians, before banning prompt-stuffing):** Vercel eve **14.8 min**, LangChain **14.9 min**, Stream Agents **38.7 min**. Side-by-side recordings: [web-side-by-side.mp4](build-speed/videos/web-side-by-side.mp4) and [ios-side-by-side.mp4](build-speed/videos/ios-side-by-side.mp4).

Reproduce: run `./setup.sh` once in `build-speed/`, then `MODEL=gemini-4-neon-high ./run-all.sh <wave>` with an unused wave number. See [build-speed/README.md](build-speed/README.md).

## SDK size

Delta over an identical minimal release baseline app on `arm64` (R8-minified APK on Android/Flutter/RN, `xcodebuild archive` `arm64` `.app`/`.ipa` on iOS). Full report, SDK versions, and native library breakdowns: [2026-12-17](sdk-size/reports/2026-12-17/REPORT.md) (previous run: [2026-12-08](sdk-size/reports/2026-12-08/REPORT.md)). Android was measured again on the published `stream-agents-android` 0.9.4, and React Native on the published `@stream-io/stream-agents` / `@stream-io/stream-agents-react-native` 0.9.7: [2026-12-18](sdk-size/reports/2026-12-18/REPORT.md).

**December 17, 2026 highlight:** Audio-only WebRTC cuts Stream Agents well below full-RTC SDKs on both native mobile platforms:
- **Android (`stream-agents-android` 0.9.4):** dropped **64%** from `+16.87 MB / +9.28 MB` to **`+6.08 MB / +3.15 MB`** (**2.45× smaller** install than LiveKit Android).
- **iOS (`stream-agents-swift` PR #14):** dropped **75%** from `+28.91 MB / +11.81 MB` to **`+7.34 MB / +3.17 MB`** (**2.62× smaller** install than LiveKit iOS).
- **React Native (`@stream-io/stream-agents-react-native` 0.9.7, `/voice` on `@stream-io/react-native-webrtc-audio-only` 156.0.2, December 18):** voice without the Stream Video SDK is **`+5.64 MB / +2.74 MB`**, against `+14.90 MB / +7.11 MB` for `stream-agents` on `/video` (**2.26× smaller** install than LiveKit React Native).

| Platform | LiveKit (install / download) | Stream Video RTC (install / download) | Stream Agents (install / download) |
| --- | ---: | ---: | ---: |
| Android (Kotlin, arm64) | +14.88 MB / +7.51 MB | +15.70 MB / +8.24 MB | **+6.08 MB / +3.15 MB** |
| iOS (Swift, arm64) | +19.25 MB / +8.49 MB | +21.31 MB / +9.04 MB | **+7.34 MB / +3.17 MB** |
| Flutter (Android arm64) | +17.10 MB / +8.17 MB | +17.59 MB / +8.21 MB | +17.91 MB / +8.32 MB |
| React Native (Android arm64 + JS) | +12.71 MB / +6.32 MB | +14.83 MB / +7.05 MB | **+5.64 MB / +2.74 MB** on `/voice` (+14.90 MB / +7.11 MB on `/video`) |

Reproduce: `./run.sh` in [sdk-size/README.md](sdk-size/README.md#running-it) builds all four platforms and writes `reports/<date>/`.

## Knowledge / RAG

Benchmarks Stream Agents' production RAG pipeline (`ingest.Split` + Turbopuffer `gcp-us-east4` BM25) against tuned BM25, dense embeddings, hybrid RRF, and fixed-size chunking across 45 Kitebase enterprise Markdown documents and 60 held-out questions (`openai/gpt-6-luna`). Full report: [2026-12-17](knowledge/reports/2026-12-17/REPORT.md).

- **Chunking quality:** Stream `ingest.Split` produced 122 passages with **0 split code blocks**, **0 orphaned table chunks**, and **100% heading coverage** (vs `fixed-1000-200`: 3 split code blocks, 14 orphaned tables, 86.9% heading coverage).
- **Direct retrieval (50 answerable) & End-to-End Agent RAG (60 questions):**

| Variant | Direct Recall@5 | Direct p50 | E2E Accuracy | E2E Retrieval p50 | E2E Turn p50 | Est. $/10k queries |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `stream-bm25` *(prod)* | 98.0% | **84 ms** | 59/60 (98.3%) | **82 ms** | **3914 ms** | **$64.00** |
| `stream-bm25-tuned` | 96.0% | **84 ms** | **60/60 (100.0%)** | 83 ms | 4065 ms | $64.00 |
| `turbopuffer-dense` | 97.0% | 330 ms | — | — | — | $64.02 |
| `turbopuffer-hybrid` | **99.0%** | 343 ms | **60/60 (100.0%)** | 329 ms | 4275 ms | $128.02 |
| `fixed-dense` | 98.0% | 331 ms | 58/60 (96.7%) | 329 ms | 4117 ms | $64.02 |

Reproduce: `./run.sh` in [knowledge/README.md](knowledge/README.md#running-it) runs all four tracks and writes `reports/<date>/REPORT.md`.

## Voice Quality Bench

External benchmarks for voice AI.

## Layout

- `shared/knowledge/`: support corpus for Kitebase, a fictional docs SaaS that also sells an e-ink tablet.
- `shared/skills/`: two skills as plain markdown, refund policy and escalation.
- `shared/fixtures/`: order data behind the `get_order_status(order_id)` tool.
- `shared/questions.yaml`: held-out test questions. Test-only: it never goes into an agent's prompt, knowledge base or working directory.
- `build-speed/`, `chat-latency/`, `knowledge/`, `sdk-size/`, `voice-concurrency/`, `voice-latency/`: one folder per benchmark.
