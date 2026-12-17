# Chat latency, 2026-12-17, gpt-6-luna (GCP us-east4)

Three agents, built from the same spec, self-hosted on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa). All three call OpenAI `gpt-6-luna`. Requests came from GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands). Each framework got 50 requests per region: 5 warmup, then 45 measured. Each request was a new conversation, and the three frameworks were interleaved in a rotating order.

**The model is OpenAI, reached from the GCP `us-east4` VM**, so every model time below includes the network from Northern Virginia to OpenAI and back. Stream's knowledge base on turbopuffer is in `gcp-us-east4` (Northern Virginia).

## Results

Measured requests only (warmup left out). TTFT runs from sending the message to the first text delta of the answer; total runs to the end of the turn. Opening the conversation is not in either; it is the last column.

| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | **Stream** | 45 | 0 | 43/45 | **1855 ms** | 6410 ms | **2253 ms** | 6634 ms | 189 ms |
| us-west2 | LangChain | 45 | 0 | 45/45 | 2032 ms | **5427 ms** | 2479 ms | **5724 ms** | **130 ms** |
| us-west2 | eve | 45 | 4 | 40/41 | 27750 ms | 47209 ms | 28049 ms | 47814 ms | 188 ms |
| europe-west4 | **Stream** | 45 | 0 | 44/45 | **2204 ms** | 7413 ms | **2476 ms** | 7983 ms | 268 ms |
| europe-west4 | eve | 45 | 0 | 45/45 | 2725 ms | **6257 ms** | 3004 ms | **6781 ms** | 271 ms |
| europe-west4 | LangChain | 45 | 0 | 43/45 | 3783 ms | 8533 ms | 4033 ms | 8830 ms | **182 ms** |

### By category

The knowledge questions call the knowledge search tool, then answer; the skill questions load a skill (and some also search) before answering. 27 knowledge and 18 skill requests per row (for `eve` in `us-west2`, 4 skill requests errored and are excluded from timing percentiles).

| Region | Framework | Knowledge TTFT p50 / p95 | Knowledge total p50 / p95 | Skill TTFT p50 / p95 | Skill total p50 / p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| us-west2 | Stream | **1461** / **5244 ms** | **1726** / **5518 ms** | **1972** / 10635 ms | **2480** / 11367 ms |
| us-west2 | LangChain | 1596 / 6920 ms | 2098 / 7142 ms | 2478 / **4788 ms** | 2879 / **5390 ms** |
| us-west2 | eve | 24320 / 37096 ms | 24499 / 37518 ms | 32723 / 50405 ms | 32971 / 50784 ms |
| europe-west4 | Stream | **1774** / 7096 ms | **1984** / 7468 ms | **2369** / **5310 ms** | **2816** / **6070 ms** |
| europe-west4 | eve | 2182 / **3790 ms** | 2448 / **3984 ms** | 4163 / 9056 ms | 4684 / 9713 ms |
| europe-west4 | LangChain | 3567 / 7103 ms | 3865 / 7333 ms | 4049 / 9707 ms | 4578 / 10072 ms |

### Key takeaways

- **Stream Agents was fastest on both TTFT p50 and Total p50 in both regions** (`1855 ms` / `2253 ms` in `us-west2`, `2204 ms` / `2476 ms` in `europe-west4`), with **0 errors** across all 90 measured requests.
- **Comparison against [2026-12-08 (us-east4)](../2026-12-08-gpt-6-luna-us-east4/REPORT.md):** Stream's TTFT p50 improved from `1973 ms` → **`1855 ms`** in `us-west2` and from `2684 ms` → **`2204 ms`** in `europe-west4`, even while the model-direct OpenAI `gpt-6-luna` baseline slowed from `521 ms` → `646 ms` TTFT p50 (and `817 ms` → `933 ms` Total p50).
- **Upstream OpenAI latency variance & `eve` degradation in `us-west2`:** OpenAI `gpt-6-luna` exhibited elevated tail latency across the entire 16:27–17:09 UTC window (all three frameworks saw higher p95s than Dec 8). During `us-west2` (16:27–16:57 UTC), `eve` hit severe stalls (`27.75 s` TTFT p50, `47.2 s` p95) and 4 empty-stream errors (`the stream ended with no answer` on `s03` ×2 and `s04` ×2); immediately afterward in `europe-west4` (16:59–17:09 UTC), `eve` recovered to `2725 ms` TTFT p50 with 0 errors and 45/45 passed, while LangChain jumped to `3783 ms` TTFT p50.

### Answer check, per category

This is a sanity check on the final reply, using the `shared/questions.yaml` expectations. It is not a quality score. Both regions are counted together (excluding the 4 errored `eve` requests).

| Framework | Knowledge | Skill |
| --- | ---: | ---: |
| Stream | 54/54 | 33/36 |
| LangChain | 54/54 | 34/36 |
| eve | 54/54 | 31/32 |

Misses (6 total across 266 completed measured requests):

- **Stream** missed `s06` 3 times (`us-west2 #13`, `us-west2 #41`, `europe-west4 #27`): all three correctly explained that Kitebase's policy provides service credits only for Business/Enterprise plans, without matching the required escalation substring.
- **LangChain** missed `s03` twice (`europe-west4 #24`, `#38`): both confirmed the duplicate charge is refundable without matching the `"full refund"` check.
- **eve** missed `s03` once (`us-west2 #24`) on the same phrasing, plus 4 empty-stream errors on `s03`/`s04` in `us-west2`.

### Baselines

Network, client to VM. The numbers are from `chatbench rtt`: 30 TCP connects to each port, before and after the run, shown as p50 across the three ports.

| Region | Before the run | After the run |
| --- | ---: | ---: |
| us-west2 | 62.1 to 62.6 ms (p95 63.4 to 64.1 ms) | 62.1 to 62.9 ms (p95 63.8 to 64.6 ms) |
| europe-west4 | 88.5 to 88.7 ms (p95 88.9 to 89.6 ms) | 88.5 to 88.7 ms (p95 89.1 to 89.5 ms) |

The model alone, from the VM (`chatbench direct`): the same questions and system prompt streamed straight to `/v1/chat/completions` with the same settings (temperature 0, `max_completion_tokens` 512, `reasoning_effort` none) and no tools. TTFT p50 **646 ms**, p95 **947 ms**. Total p50 **933 ms**, p95 **1440 ms**. 45 measured, 0 errors.

## Failures

- **Stream and LangChain:** 0 errors and 0 timeouts across all 90 measured requests each.
- **eve:** 4 errors (`the stream ended with no answer`, all in `us-west2`: `#10 s03`, `#11 s04`, `#25 s04`, `#38 s03`) and 0 errors in `europe-west4`.

## Settings, and what differed

Every framework: OpenAI `gpt-6-luna`, temperature 0, at most 512 output tokens, reasoning effort none.

- **Stream** uses the router's built-in `openai/gpt-6-luna` provider (Responses API) and searches its knowledge base on turbopuffer (`gcp-us-east4`) with BM25.
- **LangChain** uses `ChatOpenAI` over Chat Completions with `reasoning_effort="none"`, temperature 0, and `max_completion_tokens=512`, with an in-memory index embedded via OpenAI `text-embedding-3-small`.
- **eve** uses the AI SDK's OpenAI provider in Chat Completions mode (`host.chat`), with `reasoningEffort: "none"`, temperature 0, and `maxOutputTokens: 512`, with an in-memory index embedded via OpenAI `text-embedding-3-small`.
- **Reply length.** Stream averaged 172 characters (longest 490), LangChain 158 (406), eve 159 (349). No reply came near the cap.

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04.5 LTS, dedicated `chatbench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, `us-west2-a` and `europe-west4-a`, on their own `chatbench` VPC with SSH only through IAP (deleted after the run) |
| Model | OpenAI `gpt-6-luna`, temperature 0, max output 512, reasoning effort none |
| Embeddings | OpenAI `text-embedding-3-small` (LangChain, eve) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `0dbe921b49e8f921f1202c09fe25e562870f9e0f`, Turbopuffer `gcp-us-east4`, Docker, Postgres 19, Redis 7 |
| LangChain | Python 3.12, `langgraph dev` (self-hosted on the same VM) |
| eve | Node 24, `eve` (self-hosted on the same VM) |
| Times (UTC) | us-west2 16:27:28 to 16:57:44, europe-west4 16:59:31 to 17:09:25, baseline 17:10:45 to 17:11:33 |

Commands, from `chat-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=0dbe921b49e8f921f1202c09fe25e562870f9e0f infra/setup-server.sh
infra/gcp-create.sh
REPORT_DATE=2026-12-17-gpt-6-luna-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `us-west2.jsonl`, `europe-west4.jsonl`: one line per request, with the reply, timings and answer check.
- `direct.jsonl`: the model-only baseline from `gcp-us-east4`.
- `rtt-<region>-before.json`, `rtt-<region>-after.json`: every probe.
- `run-<region>.log`: the clients' output.
- `tables.md`: what `chatbench report` prints from these files.
