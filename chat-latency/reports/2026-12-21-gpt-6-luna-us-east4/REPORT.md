# Chat latency, 2026-12-21, gpt-6-luna (GCP us-east4)

Three agents, built from the same spec, self-hosted on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa). All three call OpenAI `gpt-6-luna`. Requests came from GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands). Each framework got 50 requests per region: 5 warmup, then 45 measured. Each request was a new conversation, and the three frameworks were interleaved in a rotating order.

**The model is OpenAI, reached from the GCP `us-east4` VM**, so every model time below includes the network from Northern Virginia to OpenAI and back. Stream's knowledge base on turbopuffer is in `gcp-us-east4` (Northern Virginia).

## Results

Measured requests only (warmup left out). TTFT runs from sending the message to the first text delta of the answer; total runs to the end of the turn. Opening the conversation is not in either; it is the last column.

| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | **Stream** | 45 | 0 | 43/45 | **857 ms** | 2553 ms | **1128 ms** | 2982 ms | 190 ms |
| us-west2 | LangChain | 45 | 0 | 44/45 | 1188 ms | **2054 ms** | 1448 ms | **2277 ms** | **71 ms** |
| us-west2 | eve | 45 | 0 | 44/45 | 2249 ms | 5467 ms | 2546 ms | 5933 ms | 131 ms |
| europe-west4 | **Stream** | 45 | 0 | 45/45 | **880 ms** | **1812 ms** | **1151 ms** | **2171 ms** | 268 ms |
| europe-west4 | LangChain | 45 | 0 | 44/45 | 1087 ms | 1896 ms | 1345 ms | 2370 ms | **97 ms** |
| europe-west4 | eve | 45 | 0 | 45/45 | 1860 ms | 4262 ms | 2031 ms | 4757 ms | 184 ms |

### By category

The knowledge questions call the knowledge search tool, then answer; the skill questions load a skill (and some also search) before answering. 27 knowledge and 18 skill requests per row.

| Region | Framework | Knowledge TTFT p50 / p95 | Knowledge total p50 / p95 | Skill TTFT p50 / p95 | Skill total p50 / p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| us-west2 | Stream | **808** / **1124 ms** | **1053** / **1276 ms** | **1215** / **2843 ms** | **1656** / 3198 ms |
| us-west2 | LangChain | 1091 / 1410 ms | 1302 / 1574 ms | 1575 / 2888 ms | 1984 / **3133 ms** |
| us-west2 | eve | 2062 / 3979 ms | 2163 / 4194 ms | 2751 / 8057 ms | 3168 / 8487 ms |
| europe-west4 | Stream | **857** / 1471 ms | **1071** / 1727 ms | **1176** / **1934 ms** | **1428** / **2462 ms** |
| europe-west4 | LangChain | 1040 / **1434 ms** | 1254 / **1598 ms** | 1620 / 2484 ms | 2081 / 2786 ms |
| europe-west4 | eve | 1627 / 2925 ms | 1822 / 3062 ms | 2430 / 4782 ms | 2870 / 5055 ms |

### Key takeaways

- **Stream Agents was fastest on both TTFT p50 and Total p50 in both regions — and won TTFT p95 and Total p95 in `europe-west4` — with 0 errors across all 90 measured requests:** **`857 ms` / `1128 ms`** in `us-west2` (331 ms faster TTFT p50 than LangChain, 1392 ms faster than `eve`) and **`880 ms` / `1151 ms`** in `europe-west4` (207 ms faster than LangChain, 980 ms faster than `eve`, with `45/45` answer checks passed).
- **Clean upstream OpenAI window:** With the model-direct `gpt-6-luna` baseline back down to **`399 ms` TTFT p50** (`545 ms` p95) and **`624 ms` Total p50** (`894 ms` p95) — compared to `646 ms` / `933 ms` during the Dec 17 upstream spike — all three frameworks recorded 0 errors and much tighter tails.
- **Knowledge search advantage:** Stream's Turbopuffer BM25 lookup (no embedding round trip) led Knowledge TTFT p50 by **183–283 ms** over LangChain (`808` vs `1091 ms` in `us-west2`, `857` vs `1040 ms` in `europe-west4`) and by **770–1254 ms** over `eve`.

### Answer check, per category

This is a sanity check on the final reply, using the `shared/questions.yaml` expectations. It is not a quality score. Both regions are counted together.

| Framework | Knowledge | Skill |
| --- | ---: | ---: |
| Stream | 54/54 | 34/36 |
| LangChain | 54/54 | 34/36 |
| eve | 54/54 | 35/36 |

Misses (5 total across 270 completed measured requests, all in `skill`):

- **Stream** missed `s05` once (`us-west2 #12`) and `s06` once (`us-west2 #41`), and went `45/45` in `europe-west4`.
- **LangChain** missed `s03` twice (`us-west2 #38`, `europe-west4 #24`): both confirmed the duplicate charge is refundable without matching the `"full refund"` check.
- **eve** missed `s03` once (`us-west2 #10`) on the same phrasing, and went `45/45` in `europe-west4`.

### Baselines

Network, client to VM. The numbers are from `chatbench rtt`: 30 TCP connects to each port, before and after the run, shown as p50 across the three ports.

| Region | Before the run | After the run |
| --- | ---: | ---: |
| us-west2 | 62.1 to 62.7 ms (p95 63.4 to 63.9 ms) | 62.0 to 62.6 ms (p95 63.6 to 64.2 ms) |
| europe-west4 | 88.3 to 88.4 ms (p95 89.2 to 89.3 ms) | 88.2 to 88.4 ms (p95 89.3 to 89.4 ms) |

The model alone, from the VM (`chatbench direct`): the same questions and system prompt streamed straight to `/v1/chat/completions` with the same settings (temperature 0, `max_completion_tokens` 512, `reasoning_effort` none) and no tools. TTFT p50 **399 ms**, p95 **545 ms**. Total p50 **624 ms**, p95 **894 ms**. 45 measured, 0 errors.

## Failures

0 errors and 0 timeouts across all 270 measured requests (90 per framework) and 45 direct baseline requests.

## Settings, and what differed

Every framework: OpenAI `gpt-6-luna`, temperature 0, at most 512 output tokens, reasoning effort none.

- **Stream** uses the router's built-in `openai/gpt-6-luna` provider (Responses API) and searches its knowledge base on turbopuffer (`gcp-us-east4`) with BM25.
- **LangChain** uses `ChatOpenAI` over Chat Completions with `reasoning_effort="none"`, temperature 0, and `max_completion_tokens=512`, with an in-memory index embedded via OpenAI `text-embedding-3-small`.
- **eve** uses the AI SDK's OpenAI provider in Chat Completions mode (`host.chat`), with `reasoningEffort: "none"`, temperature 0, and `maxOutputTokens: 512`, with an in-memory index embedded via OpenAI `text-embedding-3-small`.
- **Reply length.** Stream averaged 164 characters (longest 448), LangChain 164 (382), eve 168 (375). No reply came near the cap.

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04.5 LTS, dedicated `chatbench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, `us-west2-a` and `europe-west4-a`, on their own `chatbench` VPC with SSH only through IAP (deleted after the run) |
| Model | OpenAI `gpt-6-luna`, temperature 0, max output 512, reasoning effort none |
| Embeddings | OpenAI `text-embedding-3-small` (LangChain, eve) |
| Stream | router from [Agents](https://github.com/GetStream/Agents) `f6ffe36cfedd0ad7605ae70166e26459ea2b5315`, Turbopuffer `gcp-us-east4`, Docker, Postgres 19, Redis 7 |
| LangChain | Python 3.12, `langgraph dev` (self-hosted on the same VM) |
| eve | Node 24, `eve` (self-hosted on the same VM) |
| Times (UTC) | us-west2 22:43:11 to 22:48:50, europe-west4 22:50:26 to 22:55:39, baseline 22:56:45 to 22:57:18 |

Commands, from `chat-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=f6ffe36cfedd0ad7605ae70166e26459ea2b5315 infra/setup-server.sh
infra/gcp-create.sh
REPORT_DATE=2026-12-21-gpt-6-luna-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `us-west2.jsonl`, `europe-west4.jsonl`: one line per request, with the reply, timings and answer check.
- `direct.jsonl`: the model-only baseline from `gcp-us-east4`.
- `rtt-<region>-before.json`, `rtt-<region>-after.json`: every probe.
- `run-<region>.log`: the clients' output.
- `tables.md`: what `chatbench report` prints from these files.
