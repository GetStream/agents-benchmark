# Agents benchmarks

The following benchmarks compare Stream Agents against Livekit, Eve and Langchain.
It focuses on 8 different metrics

1. SDK size for React, iOS, Android, Flutter and React Native
2. Agentic Build speed. How fast can you build an agent, measured in time and token usage.
3. Chat latency. How fast does the agent respond in text only use cases
4. Voice time to first audio. And latency metrics
5. Concurrency. How many concurrent voice agents can run on a hosted server
6. Knowledge / RAG. Retrieval quality, end-to-end answer accuracy, latency and cost across chunking and search strategies
7. Voice quality bench. Interrupt benchmark, as well as quality benchmarks

## Quick High level Summary

| Winner | Benchmark | Stream Agents | LiveKit | Vercel eve | LangChain |
| --- | --- | --- | --- | --- | --- |
| **Stream Agents** — 2.3–4.7× smaller on Android/iOS/RN (LiveKit edges Flutter) | **[SDK size](#sdk-size)** (`arm64` install delta) | **+4.79 MB** Android Piccolo (**+6.08 MB** WebRTC), **+4.12 MB** iOS Piccolo (**+7.49 MB** WebRTC), **+5.64 MB** RN (`/voice`), +17.89 MB Flutter | +14.96 MB Android, +19.25 MB iOS, +12.71 MB RN, **+17.10 MB** Flutter | — | — |
| **Stream Agents** — Fastest pass (13.5 min, 1st attempt) | **[Agentic build speed](#build-speed)** (wave 15, `gemini-4-neon-high`) | **13.5 min** (192k in / 51k out, 4.7M cache) | — | 15.4 min (196k in / 57k out, 3.9M cache) | 16.4 min (164k in / 60k out, 3.3M cache) |
| **Stream Agents** — Fastest TTFT & total p50 in both regions | **[Chat latency](#chat-latency)** (TTFT / Total p50, `gpt-6-luna`) | **857 ms** US-W / **880 ms** EU (**1128** / **1151 ms** total, 0 err) | — | 2249 ms US-W / 1860 ms EU (2546 / 2031 ms total, 0 err) | 1188 ms US-W / 1087 ms EU (1448 / 1345 ms total, 0 err) |
| **Stream Agents** — Faster TTFA (−201–455 ms), Setup & RTT in all 3 regions | **[Voice latency](#voice-latency)** (3 regions, `gpt-6-luna`) | TTFA **1400–1538 ms** p50; Setup **568–1060 ms**; Audio RTT **2.1–10.3 ms** | TTFA 1739–1855 ms p50; Setup 627–1109 ms; Audio RTT 5.0–11.9 ms | — | — |
| **Stream Agents** *(only tested)* — 128 validated / 256 fresh on 1 node | **[Voice concurrency](#voice-concurrency)** (1× `n4a-standard-4`) | **128** validated / **256** fresh pod (`$0.010–$0.020`/1k min) | — | — | — |
| **Stream Agents** (`stream-bm25`) — 98.3% E2E, fastest retrieval & half hybrid cost | **[Knowledge / RAG](#knowledge--rag)** (60 Qs, Turbopuffer) | **98.3%** E2E, **73 ms** retrieval p50, **2055 ms** turn p50, **$64**/10k | — | — | — |
| **TBD** — External benchmarks | **[Voice quality bench](#voice-quality-bench)** | External benchmarks (TBD) | External benchmarks (TBD) | — | — |

## Overview

Reproducible benchmarks comparing agent frameworks (Stream Agents, LangChain, Vercel eve, and LiveKit). Each benchmark gives every framework the same task, model and data, reports every run (failed ones included), and records the commits and commands used.

| Benchmark | What it measures | Latest report |
| --- | --- | --- |
| [Chat latency](chat-latency/) | Time to first token (TTFT) and total time of a chat turn, p50/p95, for Stream, LangChain and eve | [2026-12-21 us-east4 report](chat-latency/reports/2026-12-21-gpt-6-luna-us-east4/REPORT.md) ([2026-12-17](chat-latency/reports/2026-12-17-gpt-6-luna-us-east4/REPORT.md), [2026-12-08](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md), [2026-12-03](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)) |
| [Voice latency](voice-latency/) | RTC setup, audio/video RTT and voice agent TTFA across US East, US West and Europe (Stream vs LiveKit) | [2026-12-21 Stream vs LiveKit](voice-latency/reports/2026-12-21-us-east4/REPORT.md) ([2026-12-17](voice-latency/reports/2026-12-17-us-east4/REPORT.md), [2026-12-15 FastJoin](voice-latency/reports/2026-12-15-rtc-stream-fastjoin/REPORT.md), [2026-12-08](voice-latency/reports/2026-12-08-us-east4/REPORT.md)) |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents one `n4a-standard-4` node holds, Stream Agents only | [2026-12-21 report](voice-concurrency/reports/2026-12-21-single-node/REPORT.md) ([2026-12-17](voice-concurrency/reports/2026-12-17-single-node/REPORT.md), [2026-12-03](voice-concurrency/reports/2026-12-03-single-node/REPORT.md)) |
| [Build speed](build-speed/) | Minutes for a coding agent to build the same support agent with each framework until acceptance passes | [2026-12-21 wave 15 and earlier runs](build-speed/REPORT.md) |
| [SDK size](sdk-size/) | Voice-AI SDK binary size delta (`arm64`) on Android, iOS, Flutter and React Native, Stream vs LiveKit | [2026-12-31 Android 0.9.7 / Piccolo](sdk-size/reports/2026-12-31/REPORT.md), [2026-12-30 iOS 0.9.5 / Piccolo](sdk-size/reports/2026-12-30/REPORT.md) ([2026-12-21 full report](sdk-size/reports/2026-12-21/REPORT.md), [2026-12-18](sdk-size/reports/2026-12-18/REPORT.md), [2026-12-17](sdk-size/reports/2026-12-17/REPORT.md), [2026-12-08](sdk-size/reports/2026-12-08/REPORT.md)) |
| [Knowledge / RAG](knowledge/) | Chunking, direct retrieval, end-to-end RAG accuracy, latency and cost on Turbopuffer | [2026-12-21 report](knowledge/reports/2026-12-21/REPORT.md) ([2026-12-17](knowledge/reports/2026-12-17/REPORT.md), [2026-12-09](knowledge/reports/2026-12-09/REPORT.md)) |

## Chat latency

One GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) serves all three agents; clients in GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands) send 45 measured requests per framework, each a new conversation. All three call OpenAI `gpt-6-luna` at temperature 0, 512 output tokens and reasoning effort none. Full report: [2026-12-21-gpt-6-luna-us-east4](chat-latency/reports/2026-12-21-gpt-6-luna-us-east4/REPORT.md) (previous runs: [2026-12-17](chat-latency/reports/2026-12-17-gpt-6-luna-us-east4/REPORT.md), [2026-12-08](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md), [2026-12-03](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)).

**December 21, 2026:** **Stream Agents was fastest on both TTFT p50 and Total p50 in both regions — and won TTFT p95 and Total p95 in `europe-west4`** (`857 ms` / `1128 ms` in `us-west2`, `880 ms` / `1151 ms` in `europe-west4`) with 0 errors across all 270 measured requests.

| Region | Framework | Errors | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Answer check |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | **Stream** | 0 | **857 ms** | 2553 ms | **1128 ms** | 2982 ms | 43/45 |
| us-west2 | LangChain | 0 | 1188 ms | **2054 ms** | 1448 ms | **2277 ms** | 44/45 |
| us-west2 | eve | 0 | 2249 ms | 5467 ms | 2546 ms | 5933 ms | 44/45 |
| europe-west4 | **Stream** | 0 | **880 ms** | **1812 ms** | **1151 ms** | **2171 ms** | 45/45 |
| europe-west4 | LangChain | 0 | 1087 ms | 1896 ms | 1345 ms | 2370 ms | 44/45 |
| europe-west4 | eve | 0 | 1860 ms | 4262 ms | 2031 ms | 4757 ms | 45/45 |

Baselines: client-to-VM RTT was 62.0–62.7 ms from `us-west2` and 88.2–88.4 ms from `europe-west4`. The model alone, streamed from the `us-east4` VM with no tools, had TTFT p50 **399 ms** (p95 545 ms) and Total p50 **624 ms** (p95 894 ms).

Reproduce: the `infra/` scripts in [chat-latency/README.md](chat-latency/README.md#running-it) create the VM and clients, run the benchmark and write `reports/<date>/`.

## Voice latency

### December 21, 2026: Stream Agents (FastJoin) vs LiveKit Agents

One GCP VM in `us-east4` (`c3d-standard-8`, 8 vCPU / 32 GB) hosts both the Stream Agents router (`f6ffe36cf`, FastJoin enabled) and the LiveKit Agents worker (`livekit-agents==1.7.0`), connected to Stream Video Edge and LiveKit Cloud (`US East B`). Clients in GCP `us-east4` (Northern Virginia), `us-west2` (Los Angeles), and `europe-west4` (Netherlands) run 16 measured interleaved calls per vendor (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM, `inworld/inworld-tts-2-flash` TTS) plus 35 measured same-host Opus audio and 640×360 VP8 video SFU probes per media type. Full report: [2026-12-21-us-east4](voice-latency/reports/2026-12-21-us-east4/REPORT.md).

- **Voice Agent TTFA:** Stream beat LiveKit on TTFA p50 in all three regions by **201–455 ms** (`1538 ms` vs `1739 ms` in `us-east4`, `1400 ms` vs `1855 ms` in `us-west2`, `1519 ms` vs `1838 ms` in `europe-west4`), while LiveKit held tighter p95 tails in `us-east4` and `europe-west4`. All 96 measured voice calls and 420 RTC probes succeeded with 0 errors and 96/96 answer checks passed.
- **FastJoin setup advantage:** Stream beat LiveKit on Voice Agent Setup p50 in all three regions (`568–1060 ms` vs `627–1109 ms`) and on RTC Join + Subscribe by **9–59%** (`300–949 ms` vs `732–1227 ms`).
- **Audio & Video RTC:** Stream delivered lower average audio RTT in all three regions (`2.1–10.3 ms` vs `5.0–11.9 ms`) and lower video RTT in `us-east4` and `us-west2` (`8.2–15.7 ms` vs `9.4–17.0 ms`).

**Voice Agent TTFA** (0 errors, 96/96 answer check passed):

| Region | Vendor | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| us-east4 | **Stream** | **1538 ms** | **1661 ms** | 3138 ms | **6118 ms** | **568 ms** |
| us-east4 | LiveKit | 1739 ms | 1800 ms | **2339 ms** | 6595 ms | 627 ms |
| us-west2 | **Stream** | **1400 ms** | **1411 ms** | **1819 ms** | **6119 ms** | **1036 ms** |
| us-west2 | LiveKit | 1855 ms | 1912 ms | 2395 ms | 6856 ms | 1081 ms |
| europe-west4 | **Stream** | **1519 ms** | 2276 ms | 4598 ms | 6959 ms | **1060 ms** |
| europe-west4 | LiveKit | 1838 ms | **1959 ms** | **2454 ms** | **6619 ms** | 1109 ms |

**RTC Media Latency & Setup** (Sender → Cloud SFU → Receiver, same region, 35 probes each, 0 errors):

| Region | Media | Stream RTT avg (1-way) | LiveKit RTT avg (1-way) | Stream Join+Sub | LiveKit Join+Sub |
| --- | --- | ---: | ---: | ---: | ---: |
| us-east4 | audio | **2.1 ms (1.0 ms)** | 5.0 ms (2.5 ms) | **300 ms** | 732 ms |
| us-east4 | video | **8.2 ms (4.1 ms)** | 9.4 ms (4.7 ms) | **300 ms** | 732 ms |
| us-west2 | audio | **9.6 ms (4.8 ms)** | 11.9 ms (5.9 ms) | **569 ms** | 1227 ms |
| us-west2 | video | **15.7 ms (7.9 ms)** | 17.0 ms (8.5 ms) | **569 ms** | 1227 ms |
| europe-west4 | audio | **10.3 ms (5.1 ms)** | 11.3 ms (5.7 ms) | **949 ms** | 1044 ms |
| europe-west4 | video | 17.7 ms (8.8 ms) | **17.2 ms (8.6 ms)** | **949 ms** | 1044 ms |

Earlier runs: [December 17 Stream vs LiveKit](voice-latency/reports/2026-12-17-us-east4/REPORT.md), [December 15 FastJoin vs legacy RTC](voice-latency/reports/2026-12-15-rtc-stream-fastjoin/REPORT.md) (FastJoin cut setup p50 by 36–55% vs legacy join) and [December 8 Stream vs LiveKit](voice-latency/reports/2026-12-08-us-east4/REPORT.md) (Stream 281–481 ms faster on TTFA p50 across all three regions).

Reproduce: the `infra/` scripts in [voice-latency/README.md](voice-latency/README.md) create the server and client VMs, run both suites, and write `reports/<date>/`.

## Voice concurrency

**December 21, 2026 — Validated lower-of-two ceiling: 128 agents (256 on a fresh router pod).** Two consecutive ramps (`1..512`, 120 s hold per step) ran against one `accelerate:v0.1.47` router pod on an `n4a-standard-4` GKE node (~`$112/month`) with mocked STT/LLM/TTS and `limits.max_concurrent: 0`. Full report: [2026-12-21-single-node](voice-concurrency/reports/2026-12-21-single-node/REPORT.md) (earlier runs: [2026-12-17](voice-concurrency/reports/2026-12-17-single-node/REPORT.md), [2026-12-03](voice-concurrency/reports/2026-12-03-single-node/REPORT.md)).

| Ramp | Agents held | Reply p50 / p95 at held step | Router CPU at held step |
| --- | ---: | ---: | ---: |
| 1 (fresh pod) | **256** | 1600 ms / 2080 ms | 3.15 of 3.92 |
| 2 (60 s after 512 overload) | **128** | 1480 ms / 1520 ms | 1.69 of 3.92 |

| Cost | Validated ceiling (128 agents) | Fresh pod (256 agents) |
| --- | ---: | ---: |
| Router node only (per 1,000 voice-minutes) | **$0.020** | **$0.010** |
| Including CloudSQL and Valkey (per 1,000 voice-minutes) | **$0.036** | **$0.018** |

Compared with `v0.1.36` (Dec 17), `v0.1.47` cut idle router RAM from `277 Mi` to `87 Mi`, tightened 256-agent reply p50/p95 from `1660/2380 ms` to **`1600/2080 ms`** (`2432/2432` answered, 0 dropouts), and dropped Ramp 2's 128-agent CPU from `3.55` to **`1.69`** (keeping latency flat at `1480/1520 ms`). Residual post-overload memory (`~795 Mi`) and ~0.2 idle CPU still pushed Ramp 2's 256-agent p95 (`4520 ms`) over the `3000 ms` threshold.

Reproduce: `run.sh` in [voice-concurrency/README.md](voice-concurrency/README.md) runs the ramps from Agents' `performance_benchmark/` at a pinned commit.

## Build speed

Gemini 4 Neon High (`gemini-4-neon-high`) in headless `cursor-agent` builds the same Kitebase support app with each framework, without human help and with a 3-hour cap. Build time runs from the agent's start until the first `acceptance/run.sh` pass across the Go backend, React web app and SwiftUI iOS app. Wall time continues until the agent exits. See the [design spec](build-speed/DESIGN.md) and [full report](build-speed/REPORT.md).

### Dec 21, 2026 — Parallel rerun (wave 15)

All three builds passed on **attempt 1** with real RAG retrieval, progressive skill loading, explicit Markdown checks on Web and iOS, and zero audit flags. Stream used the latest `stable` CLI (`1.29.0`), the 7-skill product-first `GetStream/agent-skills`, and latest SDKs (`stream-agents-go` `v0.12.0`, `@stream-io/stream-agents` `0.9.7`, `@stream-io/stream-agents-react` `0.9.5`, `stream-agents-swift` `0.9.3`).

| Framework | Build min | Wall min | First test (min) | Attempts | Tool calls | Acceptance history |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| [Stream Agents](build-speed/runs/stream-15/timing.json) | **13.5** | 13.7 | 10.6 | 1 | 98 | Passed all 3 phases on attempt 1 |
| [Vercel eve](build-speed/runs/eve-15/timing.json) | **15.4** | 15.8 | 12.6 | 1 | 105 | Passed all 3 phases on attempt 1 |
| [LangChain](build-speed/runs/langchain-15/timing.json) | **16.4** | 16.9 | 13.3 | 1 | 90 | Passed all 3 phases on attempt 1 |

Earlier parallel waves (full tables in [build-speed/REPORT.md](build-speed/REPORT.md)):

- **Dec 18, 2026 (wave 14, RAG + skills):** LangChain **14.9 min**, Vercel eve **22.3 min**, Stream Agents **22.9 min**.
- **Dec 17, 2026 (wave 13, RAG + skills):** LangChain **18.5 min**, Stream Agents **19.7 min**, Vercel eve **31.4 min** (LangChain and Stream both passed on attempt 1).
- **Dec 15, 2026 (wave 12, RAG + skills):** LangChain **15.8 min**, Stream Agents **16.9 min**, Vercel eve **32.0 min**.
- **Dec 9, 2026 (wave 9, RAG + skills):** Vercel eve **36.8 min**, Stream Agents **50.1 min** (solo Stream runs `22.6–28.0 min`), LangChain **60.1 min**.
- **Dec 8, 2026 (waves 1–3 medians, before banning prompt-stuffing):** Vercel eve **14.8 min**, LangChain **14.9 min**, Stream Agents **38.7 min**. Side-by-side recordings: [web-side-by-side.mp4](build-speed/videos/web-side-by-side.mp4) and [ios-side-by-side.mp4](build-speed/videos/ios-side-by-side.mp4).

Reproduce: run `./setup.sh` once in `build-speed/`, then `MODEL=gemini-4-neon-high ./run-all.sh <wave>` with an unused wave number. See [build-speed/README.md](build-speed/README.md).

## SDK size

Delta over an identical minimal release baseline app on `arm64` (R8-minified APK on Android/Flutter/RN, `xcodebuild archive` `arm64` `.app`/`.ipa` on iOS). Full report, SDK versions, and native library breakdowns: [2026-12-21](sdk-size/reports/2026-12-21/REPORT.md) (Android 0.9.7 / Piccolo: [2026-12-31](sdk-size/reports/2026-12-31/REPORT.md); iOS 0.9.5 / Piccolo: [2026-12-30](sdk-size/reports/2026-12-30/REPORT.md); previous runs: [2026-12-18](sdk-size/reports/2026-12-18/REPORT.md), [2026-12-17](sdk-size/reports/2026-12-17/REPORT.md), [2026-12-08](sdk-size/reports/2026-12-08/REPORT.md)). Install and build times for the iOS 0.9.5 run: [BUILD_TIME.md](sdk-size/reports/2026-12-30/BUILD_TIME.md).

**December 31, 2026 Android highlight (`stream-agents-android` 0.9.7 vs `livekit-android` 2.32.0):** PiccoloRTC brings Stream Agents to **`+4.79 MB / +2.74 MB`** (**3.12× smaller** install than LiveKit Android). Audio-only WebRTC is **`+6.08 MB / +3.16 MB`**.

**December 30, 2026 iOS highlight (`stream-agents-swift` 0.9.5):** PiccoloRTC brings Stream Agents to **`+4.12 MB / +1.74 MB`** (**4.67× smaller** install than LiveKit iOS). Audio-only WebRTC is **`+7.49 MB / +3.24 MB`**.

**December 21, 2026 highlight:** Audio-only WebRTC keeps Stream Agents 2.3–2.6× smaller than LiveKit across Android, iOS, and React Native (`/voice`), measured on the latest published releases:
- **Android (`stream-agents-android` 0.9.4 vs `livekit-android` 2.32.0):** **`+6.08 MB / +3.15 MB`** (**2.46× smaller** install than LiveKit Android).
- **iOS (`stream-agents-swift` 0.9.3 vs `client-sdk-swift` 2.21.0):** **`+7.38 MB / +3.18 MB`** (**2.61× smaller** install than LiveKit iOS).
- **React Native (`@stream-io/stream-agents-react-native` 0.9.7, `/voice` on `@stream-io/react-native-webrtc-audio-only` 156.0.2):** **`+5.64 MB / +2.74 MB`**, against `+14.90 MB / +7.11 MB` on `/video` (**2.25× smaller** install than LiveKit React Native).

| Platform | LiveKit (install / download) | Stream Video RTC (install / download) | Stream Agents (install / download) |
| --- | ---: | ---: | ---: |
| Android (Kotlin, arm64) | +14.96 MB / +7.54 MB | +15.70 MB / +8.24 MB | **+4.79 MB / +2.74 MB** Piccolo (**+6.08 MB / +3.16 MB** WebRTC) |
| iOS (Swift, arm64) | +19.25 MB / +8.50 MB | +21.32 MB / +9.04 MB | **+4.12 MB / +1.74 MB** Piccolo (**+7.49 MB / +3.24 MB** WebRTC) |
| Flutter (Android arm64) | **+17.10 MB / +8.17 MB** | +17.63 MB / +8.21 MB | +17.89 MB / +8.31 MB |
| React Native (Android arm64 + JS) | +12.71 MB / +6.32 MB | +14.83 MB / +7.05 MB | **+5.64 MB / +2.74 MB** on `/voice` (+14.90 MB / +7.11 MB on `/video`) |

Reproduce: `./run.sh` in [sdk-size/README.md](sdk-size/README.md#running-it) builds all four platforms and writes `reports/<date>/`.

## Knowledge / RAG

Benchmarks Stream Agents' production RAG pipeline (`ingest.Split` + Turbopuffer `gcp-us-east4` BM25) against tuned BM25, dense embeddings, hybrid RRF, and fixed-size chunking across 45 Kitebase enterprise Markdown documents and 60 held-out questions (`openai/gpt-6-luna`). Full report: [2026-12-21](knowledge/reports/2026-12-21/REPORT.md) (previous runs: [2026-12-17](knowledge/reports/2026-12-17/REPORT.md), [2026-12-09](knowledge/reports/2026-12-09/REPORT.md)).

- **Chunking quality:** Stream `ingest.Split` produced 122 passages with **0 split code blocks**, **0 orphaned table chunks**, and **100% heading coverage** (vs `fixed-1000-200`: 3 split code blocks, 14 orphaned tables, 86.9% heading coverage).
- **Direct retrieval (50 answerable) & End-to-End Agent RAG (60 questions):**

| Variant | Direct Recall@5 | Direct p50 | E2E Accuracy | E2E Retrieval p50 | E2E Turn p50 | Est. $/10k queries |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `stream-bm25` *(prod)* | 98.0% | 73 ms | **59/60 (98.3%)** | 73 ms | **2055 ms** | **$64.00** |
| `stream-bm25-tuned` | 96.0% | **72 ms** | **59/60 (98.3%)** | **71 ms** | 2099 ms | $64.00 |
| `turbopuffer-dense` | 97.0% | 327 ms | — | — | — | $64.02 |
| `turbopuffer-hybrid` | **99.0%** | 338 ms | **59/60 (98.3%)** | 325 ms | 2385 ms | $128.02 |
| `fixed-dense` | 98.0% | 322 ms | 56/60 (93.3%) | 329 ms | 2413 ms | $64.02 |

Reproduce: `./run.sh` in [knowledge/README.md](knowledge/README.md#running-it) runs all four tracks and writes `reports/<date>/REPORT.md`.

## Voice Quality Bench

External benchmarks for voice AI.

## Layout

- `shared/knowledge/`: support corpus for Kitebase, a fictional docs SaaS that also sells an e-ink tablet.
- `shared/skills/`: two skills as plain markdown, refund policy and escalation.
- `shared/fixtures/`: order data behind the `get_order_status(order_id)` tool.
- `shared/questions.yaml`: held-out test questions. Test-only: it never goes into an agent's prompt, knowledge base or working directory.
- `build-speed/`, `chat-latency/`, `knowledge/`, `sdk-size/`, `voice-concurrency/`, `voice-latency/`: one folder per benchmark.
