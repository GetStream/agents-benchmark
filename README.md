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

## Concurrency for Voice

See how many concurrent voice agents can run on a single Google Cloud server. 

Vendors: Stream Agents only

## Agentic Build Speed

Build customer support using Neon & Cursor. Measure how long it takes before the app is built and passes quality checks for React & iOS.

## SDK size

SDK size for voice AI capable usage on Android, iOS, Flutter and RN.

Vendors: Stream, Livekit

## Voice Quality Bench

External benchmarks for voice AI. 


Three reproducible benchmarks of agent frameworks: LangChain, Stream Agents and Vercel eve. Each one gives every framework the same task, model and data, reports every run (failed ones included), and records the commits and commands it used.

| Benchmark | What it measures | Status |
| --- | --- | --- |
| [Chat latency](chat-latency/) | Time to first token (TTFT) and total time of a chat turn, p50/p95, for all three | [2026-12-08 us-east4 report](chat-latency/reports/2026-12-08-gpt-6-luna-us-east4/REPORT.md) ([2026-12-03 eu-south1](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md)) |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents one node holds, Stream Agents only | Not validated: [2026-12-03 report](voice-concurrency/reports/2026-12-03-single-node/REPORT.md) |
| [Build speed](build-speed/) | Minutes for a coding agent to build the same support agent with each framework until acceptance passes | In progress |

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

In progress: runs are underway. Results and videos will land in [build-speed/](build-speed/).

Reproduce: `setup.sh` once, then `run.sh <framework> <n>`, as in [build-speed/README.md](build-speed/README.md).

## Layout

- `shared/knowledge/`: support corpus for Kitebase, a fictional docs SaaS that also sells an e-ink tablet.
- `shared/skills/`: two skills as plain markdown, refund policy and escalation.
- `shared/fixtures/`: order data behind the `get_order_status(order_id)` tool.
- `shared/questions.yaml`: held-out test questions. Test-only: it never goes into an agent's prompt, knowledge base or working directory.
- `build-speed/`, `chat-latency/`, `voice-concurrency/`: one folder per benchmark.
