# Agents benchmarks

Three reproducible benchmarks of agent frameworks: LangChain, Stream Agents and Vercel eve. Each one gives every framework the same task, model and data, reports every run (failed ones included), and records the commits and commands it used.

| Benchmark | What it measures | Status |
| --- | --- | --- |
| [Chat latency](chat-latency/) | Time to first token (TTFT) and total time of a chat turn, p50/p95, for all three | [2026-12-03 report](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md) |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents one node holds, Stream Agents only | Not validated: [2026-12-03 report](voice-concurrency/reports/2026-12-03-single-node/REPORT.md) |
| [Build speed](build-speed/) | Minutes for a coding agent to build the same support agent with each framework until acceptance passes | In progress |

## Chat latency

One Nebius VM in eu-south1 serves all three agents; clients in GCP us-west2 (Los Angeles) and europe-west4 (Netherlands) send 45 measured requests per framework, each a new conversation. All three call OpenAI `gpt-6-luna` at temperature 0, 512 output tokens and reasoning effort none. Full report: [2026-12-03-gpt-6-luna](chat-latency/reports/2026-12-03-gpt-6-luna/REPORT.md).

| Region | Framework | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Answer check |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| us-west2 | Stream | 1387 ms | 2270 ms | 1607 ms | 2527 ms | 43/45 |
| us-west2 | LangChain | 1510 ms | 2555 ms | 1788 ms | 2849 ms | 45/45 |
| us-west2 | eve | 2146 ms | 5325 ms | 2412 ms | 5696 ms | 43/45 |
| europe-west4 | Stream | 1189 ms | 2872 ms | 1419 ms | 3258 ms | 42/45 |
| europe-west4 | LangChain | 1496 ms | 2901 ms | 1796 ms | 3343 ms | 44/45 |
| europe-west4 | eve | 2041 ms | 4637 ms | 2361 ms | 5178 ms | 43/45 |

Baselines: client-to-VM RTT is about 154 ms from us-west2 and 35 ms from europe-west4. The model alone, streamed from the VM with no tools, has TTFT p50 637 ms (p95 910 ms). Every answer takes at least two model calls (choose a tool, then answer), so about 1.3 s plus one RTT is the floor.

The answer check is a sanity check, not a quality score. It was rescored from the saved replies after a fix that accepts either dash form (s01's "5–10 business days"); every remaining miss is one question, s03, where the agent asks for a date or sends the customer to support instead of refunding a duplicate charge.

Caveat: Stream's router raises reasoning effort to low on the turn that answers a tool result, at the default temperature. Every Stream answer here follows a tool result, so its answer turns ran at low while LangChain and eve stayed at none.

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
