# Agents benchmarks

Three reproducible benchmarks of agent frameworks. Each one runs the same task, model and data for every framework, reports every run (failed ones included), and records the commits and commands it used.

| Benchmark | What it measures | Stream Agents | LangChain | Vercel eve | Report |
| --- | --- | --- | --- | --- | --- |
| [Build speed](build-speed/) | Minutes for Opus 5.5 in Cursor to build the same support agent (Go backend, React web, Swift iOS) until acceptance passes | TBD | TBD | TBD | TBD |
| [Chat latency](chat-latency/) | Time to first token and total time, p50/p95, from California and the EU against agents self-hosted on Nebius | TBD | TBD | TBD | TBD |
| [Voice concurrency](voice-concurrency/) | Mocked voice agents held by one n4a-standard-4 GKE node | TBD | n/a | n/a | TBD |

## Layout

- `shared/knowledge/`: support corpus for Kitebase, a fictional docs SaaS that also sells an e-ink tablet.
- `shared/skills/`: two skills as plain markdown, refund policy and escalation.
- `shared/fixtures/`: order data behind the `get_order_status(order_id)` tool.
- `shared/questions.yaml`: held-out test questions. Test-only: it never goes into an agent's prompt, knowledge base or working directory.
- `build-speed/`, `chat-latency/`, `voice-concurrency/`: one folder per benchmark.
