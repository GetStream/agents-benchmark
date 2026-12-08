# Chat latency, 2026-12-08, gpt-6-luna (GCP us-east4)

Three agents, built from the same spec, self-hosted on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa — the same CPU family and sizing as the 2026-12-03 Nebius `eu-south1` run, moved to US-east because Nebius has no US-east region). All three call OpenAI `gpt-6-luna`. Requests came from GCP `us-west2` (Los Angeles) and `europe-west4` (Netherlands). Each framework got 50 requests per region: 5 warmup, then 45 measured. Each request was a new conversation, and the three frameworks were interleaved in a rotating order.

**The model is OpenAI, reached from the GCP us-east4 VM**, so every model time below includes the network from Northern Virginia to OpenAI and back. Stream's knowledge base on turbopuffer also moved to `gcp-us-east4` (Northern Virginia).

## Results

Measured requests only (warmup left out). TTFT runs from sending the message to the first text delta of the answer; total runs to the end of the turn. Opening the conversation is not in either; it is the last column.

| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | LangChain | 45 | 0 | 45/45 | 1590 ms | 4005 ms | 2017 ms | 4765 ms | 70 ms |
| us-west2 | Stream | 45 | 0 | 43/45 | 1973 ms | 4273 ms | 2240 ms | 4633 ms | 206 ms |
| us-west2 | eve | 45 | 0 | 43/45 | 2420 ms | 7005 ms | 2693 ms | 7459 ms | 131 ms |
| europe-west4 | LangChain | 45 | 0 | 44/45 | 1841 ms | 4135 ms | 2174 ms | 4906 ms | 99 ms |
| europe-west4 | eve | 45 | 0 | 45/45 | 2384 ms | 4647 ms | 2596 ms | 5228 ms | 271 ms |
| europe-west4 | Stream | 45 | 0 | 43/45 | 2684 ms | 8681 ms | 2902 ms | 8872 ms | 286 ms |

### By category

The knowledge questions call the knowledge search tool, then answer; the skill questions load a skill (and some also search) before answering. 27 knowledge and 18 skill requests per row.

| Region | Framework | Knowledge TTFT p50 / p95 | Knowledge total p50 / p95 | Skill TTFT p50 / p95 | Skill total p50 / p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| us-west2 | LangChain | 1507 / 1999 ms | 1906 / 2403 ms | 2422 / 5346 ms | 3090 / 6037 ms |
| us-west2 | Stream | 1868 / 3652 ms | 2144 / 3960 ms | 2175 / 5426 ms | 2314 / 5899 ms |
| us-west2 | eve | 2105 / 3475 ms | 2343 / 3776 ms | 3103 / 17183 ms | 3655 / 17454 ms |
| europe-west4 | LangChain | 1653 / 2287 ms | 2040 / 2673 ms | 2903 / 14061 ms | 3507 / 14473 ms |
| europe-west4 | eve | 2073 / 4406 ms | 2210 / 4523 ms | 2928 / 6196 ms | 3270 / 6855 ms |
| europe-west4 | Stream | 2316 / 5704 ms | 2486 / 5893 ms | 3350 / 10233 ms | 3781 / 10597 ms |

### Why Stream trailed LangChain here

Stream's router logs every model call (`model call timing`) and tool execution (`a tool call came back`), so we can separate router/retrieval time from OpenAI time:

- **Retrieval and tool overhead were negligible:** Turbopuffer `lookup` in `gcp-us-east4` took **16 ms p50** (24–28 ms p95, max 29 ms), `load_skill` took **0 ms**, and OpenAI prompt caching hit on 100% of calls.
- **OpenAI `/v1/responses` with `reasoning.effort: low` drove the regression:** Stream uses the Responses API and raises `reasoning.effort` to `low` on the turn that answers a tool result (`toolReplyEffort` in `internal/harness/harness.go`), while LangChain and eve stay on `/v1/chat/completions` with `reasoning_effort: none`.
  - During `us-west2` (18:09–18:17 UTC): Stream's 1st call (`effort=none`) had TTFT p50 945 ms / duration p50 1112 ms; its 2nd call (`effort=low`) had TTFT p50 476 ms / duration p50 720 ms, with `reasoning_tokens > 0` on 7/56 calls (up to 222 tokens).
  - During `europe-west4` (18:19–18:27 UTC): Stream's 1st call (`effort=none`) improved to TTFT p50 710 ms / duration p50 886 ms, **but its 2nd call (`effort=low`) jumped to TTFT p50 1468 ms and p95 7739 ms (max 9415 ms)**, with `reasoning_tokens > 0` on 9/53 calls (up to 199 tokens).

Comparing against [2026-12-03 (eu-south1)](../2026-12-03-gpt-6-luna/REPORT.md): moving the server from Madrid to Northern Virginia dropped the direct model-only TTFT p50 from 637 ms to **521 ms** (p95 910 ms → 728 ms) and cut `us-west2` RTT from 154 ms to **61 ms** (while increasing `europe-west4` RTT from 35 ms to **88.5 ms**). However, OpenAI's live `gpt-6-luna` latency variance was significantly higher during this run (LangChain's `us-west2` p95 rose from 2555 ms to 4005 ms despite ~93 ms lower client-to-server RTT), and OpenAI's Responses API at `reasoning.effort: low` degraded sharply during the `europe-west4` window.

### Answer check, per category

This is a sanity check on the final reply, using the `shared/questions.yaml` expectations. It is not a quality score. Both regions are counted together.

| Framework | Knowledge | Skill |
| --- | ---: | ---: |
| Stream | 54/54 | 32/36 |
| LangChain | 54/54 | 35/36 |
| eve | 54/54 | 34/36 |

Misses (7 total across 270 measured requests):

- **Stream** missed `s03` 3 times by asking for the charge date in August before refunding, and missed `s01` once (`us-west2 #08`) by omitting "5–10 business days".
- **eve** missed `s03` twice: `us-west2 #10` sent the customer to support instead of refunding, and `us-west2 #24` phrased it as `"eligible for a full $58 refund"` (which misses the substring `"full refund"`).
- **LangChain** missed `s03` once (`europe-west4 #38`) by telling the customer to contact support to process the refund.

### Baselines

Network, client to VM. The numbers are from `chatbench rtt`: 30 TCP connects to each port, before and after the run, shown as p50 across the three ports.

| Region | Before the run | After the run |
| --- | ---: | ---: |
| us-west2 | 61.0 to 61.6 ms (p95 62.1 to 62.9 ms) | 60.9 to 61.3 ms (p95 62.4 to 62.6 ms) |
| europe-west4 | 88.3 to 88.6 ms (p95 89.1 to 89.3 ms) | 88.3 to 88.7 ms (p95 89.1 to 89.4 ms) |

The model alone, from the VM (`chatbench direct`): the same questions and system prompt streamed straight to `/v1/chat/completions` with the same settings (temperature 0, `max_completion_tokens` 512, `reasoning_effort` none) and no tools. TTFT p50 **521 ms**, p95 **728 ms**. Total p50 **817 ms**, p95 **1278 ms**. 45 measured, 0 errors.

A framework's TTFT includes at least one client-to-VM round trip and at least two model calls: one to choose the tool, one to answer. So about 1.05 s (twice the model-only TTFT) plus 1 RTT (~1.1 s from `us-west2`, ~1.15 s from `europe-west4`) is roughly the lowest TTFT possible.

## Failures

- **Errors: none.** There were 0 errors and 0 timeouts in 315 measured requests (3 frameworks × 2 regions × 45, plus 45 for the baseline).
- **Router config change:** Vision-Agents `main` now requires `DEVELOPMENT=true` alongside `ROUTER_AUTH_MODE=noauth`; `agents/stream/compose.yaml` was updated accordingly before the run.

## Settings, and what differed

Every framework: OpenAI `gpt-6-luna`, temperature 0, at most 512 output tokens, reasoning effort none. `gpt-6-luna` accepts temperature 0 at effort none. It refuses function tools on `/v1/chat/completions` at any other effort, and it refuses `max_tokens`, so the cap goes as `max_completion_tokens`.

- **Stream** uses the router's built-in `openai/gpt-6-luna` provider (Responses API). Each session sends temperature 0 and `max_output_tokens` 512. The provider asks for effort none unless the request names one. **The router raises reasoning to low on the turn that answers a tool result** (`toolReplyEffort` in `internal/harness/harness.go`), dropping temperature on that turn. Every Stream answer here follows a tool result, so its answer turns ran at effort low at the default temperature while LangChain and eve stayed at none.
- **LangChain** uses `ChatOpenAI` over Chat Completions with `reasoning_effort="none"`, temperature 0 and `max_tokens=512`, sent as `max_completion_tokens`. Every turn stays at none.
- **eve** uses the AI SDK's OpenAI provider in Chat Completions mode (`host.chat`), with `reasoningEffort: "none"`, temperature 0 and `maxOutputTokens` 512 as default settings. Every turn stays at none.
- **Retrieval.** Stream searches its knowledge base on turbopuffer with BM25, in GCP `us-east4` (Northern Virginia) — 16 ms p50 lookup latency. LangChain and eve keep an in-memory index on the VM and embed each query with `text-embedding-3-small` at OpenAI. All three return the top 4 results.
- **Server mode.** None of the servers checks auth: the router uses `ROUTER_AUTH_MODE=noauth` with `DEVELOPMENT=true`, eve uses `none()`, and LangGraph runs `langgraph dev`. The ports were open only to the two clients (both GCP VPC firewall and VM `ufw`/`DOCKER-USER`). Stream sessions are `incognito`.
- **Session setup** is measured separately, as the last column. For Stream it is the Go SDK opening a text session (HTTP + WebSocket); for LangChain, `POST /threads`; for eve, `POST /eve/v1/session` plus opening its stream.
- **Reply length.** Stream averaged 145 characters (longest 306), LangChain 162 (392), eve 163 (392). No reply came near the cap.

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC 9B14 Genoa), Ubuntu 24.04.5 LTS, dedicated `chatbench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, `us-west2-a` and `europe-west4-a`, on their own `chatbench` VPC with SSH only through IAP (deleted after the run) |
| Model | OpenAI `gpt-6-luna`, temperature 0, max output 512, reasoning effort none (Stream: low on the reply to a tool result, see above) |
| Embeddings | OpenAI `text-embedding-3-small` (LangChain, eve) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `8a61aced1aa116c5f2205ea19417e63c391051eb`, Turbopuffer `gcp-us-east4`, Docker 29.1.3, Postgres 19, Redis 7; Go SDK `v0.6.1-0.20261208174455-8a61aced1aa1` |
| LangChain | langchain 1.5.2, langchain-openai 1.8.6, langgraph 1.2.25, langgraph-api 0.19.3, langgraph-cli 0.4.45, Python 3.12.3 |
| eve | eve 1.7.0, ai 7.0.188, @ai-sdk/openai 4.0.128, Node 24.11.1 |
| Times (UTC) | us-west2 18:09:42 to 18:17:18, europe-west4 18:19:05 to 18:27:47, baseline 18:28:44 to 18:29:26 |

Commands, from `chat-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=8a61aced1aa116c5f2205ea19417e63c391051eb infra/setup-server.sh
infra/gcp-create.sh
REPORT_DATE=2026-12-08-gpt-6-luna-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `us-west2.jsonl`, `europe-west4.jsonl`: one line per request, with the reply, timings and answer check.
- `direct.jsonl`: the model-only baseline from `gcp-us-east4`.
- `rtt-<region>-before.json`, `rtt-<region>-after.json`: every probe.
- `run-<region>.log`: the clients' output.
- `tables.md`: what `chatbench report` prints from these files.
