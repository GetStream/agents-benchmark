# Chat latency, 2026-12-03

Three agents, built from the same spec, self-hosted on one Nebius VM in eu-south1 (its address geolocates to Madrid), all calling OpenAI `gpt-4.1-mini`. Requests came from GCP us-west2 (Los Angeles) and europe-west4 (Netherlands). Each framework got 50 requests per region: 5 warmup, then 45 measured. Each request was a new conversation, and the three frameworks were interleaved in a rotating order.

**The model is OpenAI, reached from the Nebius VM**, so every model time below includes the network from the VM to OpenAI and back.

## Results

Measured requests only (warmup left out). TTFT runs from sending the message to the first text delta of the answer; total runs to the end of the turn. Opening the conversation is not in either; it is the last column.

| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | Stream | 45 | 0 | 30/45 | 1456 ms | 2011 ms | 1848 ms | 2624 ms | 482 ms |
| us-west2 | LangChain | 45 | 0 | 42/45 | 1788 ms | 2550 ms | 2234 ms | 3437 ms | 163 ms |
| us-west2 | eve | 45 | 0 | 36/45 | 1912 ms | 2519 ms | 2548 ms | 3729 ms | 314 ms |
| europe-west4 | Stream | 45 | 0 | 31/45 | 1315 ms | 1693 ms | 1769 ms | 2395 ms | 119 ms |
| europe-west4 | LangChain | 45 | 0 | 42/45 | 1580 ms | 2363 ms | 2106 ms | 3401 ms | 42 ms |
| europe-west4 | eve | 45 | 0 | 39/45 | 1779 ms | 2581 ms | 2245 ms | 3340 ms | 72 ms |

### Knowledge questions only

Every framework passes these (54/54 for Stream and LangChain, 52/54 for eve), so this is the like-for-like comparison. 27 measured requests per row.

| Region | Framework | TTFT p50 | TTFT p95 | Total p50 | Total p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| us-west2 | Stream | 1483 ms | 1962 ms | 1836 ms | 2352 ms |
| us-west2 | LangChain | 1771 ms | 2165 ms | 2160 ms | 2583 ms |
| us-west2 | eve | 1947 ms | 2360 ms | 2401 ms | 3466 ms |
| europe-west4 | Stream | 1399 ms | 1808 ms | 1771 ms | 2395 ms |
| europe-west4 | LangChain | 1587 ms | 2222 ms | 2003 ms | 2695 ms |
| europe-west4 | eve | 1829 ms | 2165 ms | 2182 ms | 2734 ms |

### Baselines

Network, client to VM. The numbers are from `chatbench rtt`: 30 TCP connects to each port, before and after the run. p50 is shown; p95 was within 3 ms of it.

| Region | Before the run | After the run |
| --- | ---: | ---: |
| us-west2 | 153.8 to 154.1 ms | 153.7 to 153.8 ms |
| europe-west4 | 32.4 to 32.6 ms | 32.4 to 32.7 ms |

The model alone, from the VM (`chatbench direct`): the same questions and system prompt streamed straight to `/v1/chat/completions` with the same temperature and cap, and no tools. TTFT p50 482 ms, p95 666 ms. Total p50 958 ms, p95 1285 ms. 45 measured, 0 errors.

A framework's TTFT includes at least one client-to-VM round trip and at least two model calls: one to choose the knowledge search or skill tool, one to answer. So about 1.0 s (twice the model-only TTFT) plus 1 RTT is roughly the lowest TTFT possible.

## Failures

- **Errors: none.** There were 0 errors and 0 timeouts in 315 measured requests (3 frameworks × 2 regions × 45, plus 45 for the baseline).
- **Answer check.** This is a sanity check on the final reply, using the `shared/questions.yaml` expectations. It is not a quality score.

| Framework | Knowledge | Skill |
| --- | ---: | ---: |
| Stream | 54/54 | 7/36 |
| LangChain | 54/54 | 30/36 |
| eve | 52/54 | 23/36 |

  Stream fails most skill questions. The router logs show that `load_skill` was called in every Stream session for s01 to s04 and s06. The router's stored skills hold their full text, and `load_skill` returns it. Even so, the replies for s01 to s04 ask the customer to confirm details instead of applying the policy, for example "could you please confirm the exact date and amount". For s05 (a security incident), Stream never loaded the escalation skill. Nothing was tuned to change this, as the benchmark rules require. It is the router at this commit with this model.
  LangChain misses s01 five times and s02 once. eve misses s03 six times, s05 four times, s01 three times, and k02 and k08 once each.
  Shorter replies finish sooner, and Stream's were the shortest: 154 characters on average, against 176 for LangChain and 187 for eve. The knowledge-only table above is the comparison without that effect.
- **Run infrastructure.** This changed no measurement. The first VM was recreated before any run, because the setup script's sync deleted its `~/.ssh`. That is fixed in `infra/setup-server.sh`. The first GCP clients had no SSH path: the shared project's default network allows IAP SSH only to other teams' tags. They were recreated in a network of their own.

## What differed between frameworks

- **Reply cap.** LangChain, eve and the baseline sent `max_tokens` 512. Stream sent no cap per session, so the router's default of 2048 applied. Its custom models send a cap as both `max_tokens` and `max_completion_tokens`, which OpenAI refuses together, and `gpt-4.1-mini` isn't in the router's built-in OpenAI catalog. No reply came near either cap: the longest was 432 characters.
- **Retrieval.** Stream searches its knowledge base on turbopuffer with BM25, in GCP europe-west3 (Frankfurt), so each search leaves the VM. LangChain and eve keep an in-memory index on the VM, but embed each query with `text-embedding-3-small` at OpenAI, so each of their searches also makes a network call. All three return the top 4 results.
- **API.** Stream reaches OpenAI through the router's custom-model (Chat Completions) client. LangChain uses `ChatOpenAI`, and eve uses `@ai-sdk/openai-compatible`; both stream Chat Completions.
- **Server mode.** None of the servers checks auth: the router uses `ROUTER_AUTH_MODE=noauth`, eve uses `none()`, and LangGraph runs `langgraph dev` (the in-memory Agent Server, no license). The ports were open only to the two clients. Stream sessions are `incognito`, so the router keeps no conversation history. LangGraph keeps threads in memory, and eve keeps sessions in its local workflow world.
- **Session setup** is measured separately, as the last column. For Stream it is the Go SDK opening a text session (an HTTP call plus a WebSocket). For LangChain it is `POST /threads`; for eve, `POST /eve/v1/session` plus opening its stream.

## Setup

| | |
| --- | --- |
| Server | Nebius `computeinstance-e07g4v7ncq7y7azt4f`, eu-south1, cpu-d3 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04 |
| Clients | GCP e2-small, Debian 12, us-west2-a and europe-west4-a (deleted after the run) |
| Model | OpenAI `gpt-4.1-mini`, temperature 0, max tokens 512 (Stream: see above) |
| Embeddings | OpenAI `text-embedding-3-small` (LangChain, eve) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `8db8cb031af8`, Docker 29.1.3, Postgres 19, Redis 7; Go SDK `v0.6.1-0.20261203154416-8db8cb031af8` |
| LangChain | langchain 1.5.2, langchain-openai 1.8.6, langgraph 1.2.25, langgraph-api 0.19.3, langgraph-cli 0.4.45, Python 3.12.3 |
| eve | eve 1.7.0, ai 7.0.188, @ai-sdk/openai-compatible 3.0.98, Node 24.11.1 |
| Code | agents-benchmarks `7dae46e` for the agents and `chatbench`; the IAP and retry changes to `infra/` are in the commit that adds this report |
| Times (UTC) | us-west2 18:26:33 to 18:33:26, europe-west4 18:34:44 to 18:40:19, baseline 18:41:22 to 18:42:09 |

Commands, from `chat-latency/`:

```bash
infra/nebius-create.sh
VA_COMMIT=8db8cb031af8 infra/setup-server.sh
infra/gcp-create.sh
infra/run-bench.sh        # per region: chatbench rtt, run, rtt; then chatbench direct on the VM
infra/gcp-delete.sh
```

## Raw results

- `us-west2.jsonl`, `europe-west4.jsonl`: one line per request, with the reply, timings and answer check.
- `direct.jsonl`: the model-only baseline.
- `rtt-<region>-before.json`, `rtt-<region>-after.json`: every probe.
- `run-<region>.log`: the clients' output.
- `tables.md`: what `chatbench report` prints from these files. Its RTT table lists the "after" files first.
