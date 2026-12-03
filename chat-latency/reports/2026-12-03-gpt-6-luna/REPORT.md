# Chat latency, 2026-12-03, gpt-6-luna

Three agents, built from the same spec, self-hosted on one Nebius VM in eu-south1 (its address geolocates to Madrid), all calling OpenAI `gpt-6-luna`. Requests came from GCP us-west2 (Los Angeles) and europe-west4 (Netherlands). Each framework got 50 requests per region: 5 warmup, then 45 measured. Each request was a new conversation, and the three frameworks were interleaved in a rotating order.

**The model is OpenAI, reached from the Nebius VM**, so every model time below includes the network from the VM to OpenAI and back.

## Results

Measured requests only (warmup left out). TTFT runs from sending the message to the first text delta of the answer; total runs to the end of the turn. Opening the conversation is not in either; it is the last column.

| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-west2 | Stream | 45 | 0 | 43/45 | 1387 ms | 2270 ms | 1607 ms | 2527 ms | 484 ms |
| us-west2 | LangChain | 45 | 0 | 45/45 | 1510 ms | 2555 ms | 1788 ms | 2849 ms | 213 ms |
| us-west2 | eve | 45 | 0 | 43/45 | 2146 ms | 5325 ms | 2412 ms | 5696 ms | 315 ms |
| europe-west4 | Stream | 45 | 0 | 42/45 | 1189 ms | 2872 ms | 1419 ms | 3258 ms | 126 ms |
| europe-west4 | LangChain | 45 | 0 | 44/45 | 1496 ms | 2901 ms | 1796 ms | 3343 ms | 45 ms |
| europe-west4 | eve | 45 | 0 | 43/45 | 2041 ms | 4637 ms | 2361 ms | 5178 ms | 77 ms |

### By category

The knowledge questions call the knowledge search tool, then answer; the skill questions load a skill (and some also search) before answering. 27 knowledge and 18 skill requests per row.

| Region | Framework | Knowledge TTFT p50 / p95 | Knowledge total p50 / p95 | Skill TTFT p50 / p95 | Skill total p50 / p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| us-west2 | Stream | 1355 / 1630 ms | 1554 / 1820 ms | 1626 / 3713 ms | 1848 / 3943 ms |
| us-west2 | LangChain | 1468 / 1771 ms | 1701 / 2115 ms | 2013 / 2591 ms | 2540 / 2900 ms |
| us-west2 | eve | 1956 / 2894 ms | 2238 / 3035 ms | 3558 / 6259 ms | 4120 / 6529 ms |
| europe-west4 | Stream | 1157 / 1740 ms | 1369 / 2091 ms | 1458 / 3906 ms | 1695 / 4158 ms |
| europe-west4 | LangChain | 1385 / 1793 ms | 1599 / 2027 ms | 2081 / 3349 ms | 2481 / 3539 ms |
| europe-west4 | eve | 1905 / 2450 ms | 2112 / 2659 ms | 3564 / 4667 ms | 3934 / 5194 ms |

### Answer check, per category

This is a sanity check on the final reply, using the `shared/questions.yaml` expectations. It is not a quality score. Both regions are counted together.

**Rescored.** The first scoring rejected every s01 answer, which writes "5–10 business days" with an en dash against the expectation's hyphen. The check now normalizes dashes, quotes and spaces as build-speed's acceptance checker does, and all three frameworks were rescored from their saved replies (`chatbench rescore`, no rerun); only the 18 measured s01 results changed, all to passed.

| Framework | Knowledge | Skill |
| --- | ---: | ---: |
| Stream | 54/54 | 31/36 |
| LangChain | 54/54 | 35/36 |
| eve | 54/54 | 32/36 |

Every remaining miss is s03 (a duplicate $58 charge from August, which the refund skill says is always refunded in full). Stream missed it 5 times, eve 4 times, LangChain once:

- **Stream** asks for the charge date instead of refunding ("What was the date of the duplicate $58 charge in August?"). The skill does say to ask for the date and amount when the customer has not given them; the customer gave only the month.
- **eve** (3 of 4) and **LangChain** (1) say the duplicate is refundable but send the customer to support rather than refunding it. eve's fourth miss (us-west2 #24) says the duplicate "is refundable" and where the refund goes, but never says it will be refunded or refunded in full; it is the closest of the misses to a wording difference.

### Baselines

Network, client to VM. The numbers are from `chatbench rtt`: 30 TCP connects to each port, before and after the run, shown as p50 across the three ports.

| Region | Before the run | After the run |
| --- | ---: | ---: |
| us-west2 | 153.6 to 154.4 ms (p95 209 to 235 ms) | 153.8 to 154.1 ms (p95 164 to 165 ms) |
| europe-west4 | 35.0 to 35.3 ms | 34.9 to 35.2 ms |

The model alone, from the VM (`chatbench direct`): the same questions and system prompt streamed straight to `/v1/chat/completions` with the same settings (temperature 0, `max_completion_tokens` 512, `reasoning_effort` none) and no tools. TTFT p50 637 ms, p95 910 ms. Total p50 884 ms, p95 1457 ms. 45 measured, 0 errors.

A framework's TTFT includes at least one client-to-VM round trip and at least two model calls: one to choose the tool, one to answer. So about 1.3 s (twice the model-only TTFT) plus 1 RTT is roughly the lowest TTFT possible.

## Failures

- **Errors: none.** There were 0 errors and 0 timeouts in 315 measured requests (3 frameworks × 2 regions × 45, plus 45 for the baseline).
- **Answer check.** See above. After the s01 rescoring, every miss is s03.
- **Smoke test.** Before the run, one LangChain request in the smoke test failed with `EOF` on `POST /threads`. LangGraph logged no error. `chatbench` had reused an idle connection that uvicorn's 5 s keep-alive was closing: about 6 s pass between two requests to one framework. The client now drops idle connections after 4 s, and there was no such failure in the run. No measured request was retried.
- **RTT.** us-west2's "before" probes have a tail (p95 209 to 235 ms against a 154 ms p50) that the "after" probes don't. The p50 is the same.

## Settings, and what differed

Every framework: OpenAI `gpt-6-luna`, temperature 0, at most 512 output tokens, reasoning effort none. `gpt-6-luna` accepts temperature 0 at effort none. It refuses function tools on `/v1/chat/completions` at any other effort, and it refuses `max_tokens`, so the cap goes as `max_completion_tokens`.

- **Stream** uses the router's built-in `openai/gpt-6-luna` provider (Responses API). Each session sends temperature 0 and `max_output_tokens` 512. The provider asks for effort none unless the request names one. **The router raises reasoning to low on the turn that answers a tool result** (`toolReplyEffort` in `internal/harness/harness.go`). On that turn the provider drops the temperature, since OpenAI refuses one above effort none. Every Stream answer here comes after a tool result (a knowledge search or a skill load), so the turn that writes the answer runs at effort low, at the default temperature. The turn that chooses the tool runs at none and temperature 0. This is the router's own behavior, not configured for this benchmark.
- **LangChain** uses `ChatOpenAI` over Chat Completions with `reasoning_effort="none"`, temperature 0 and `max_tokens=512`, which it sends as `max_completion_tokens`. Every turn stays at none.
- **eve** uses the AI SDK's OpenAI provider in Chat Completions mode (`host.chat`), with `reasoningEffort: "none"`, temperature 0 and `maxOutputTokens` 512 as default settings. Every turn stays at none. eve also sends `prompt_cache_key` and `safety_identifier` with each request, as it does for any OpenAI model.
- **Retrieval.** Stream searches its knowledge base on turbopuffer with BM25, in GCP europe-west3 (Frankfurt). LangChain and eve keep an in-memory index on the VM, but embed each query with `text-embedding-3-small` at OpenAI. Each search therefore makes one network call in all three. All three return the top 4 results.
- **Server mode.** None of the servers checks auth: the router uses `ROUTER_AUTH_MODE=noauth`, eve uses `none()`, and LangGraph runs `langgraph dev` (the in-memory Agent Server, no license). The ports were open only to the two clients. Stream sessions are `incognito`, so the router keeps no conversation history.
- **Session setup** is measured separately, as the last column. For Stream it is the Go SDK opening a text session (an HTTP call plus a WebSocket). For LangChain it is `POST /threads`; for eve, `POST /eve/v1/session` plus opening its stream.
- **Reply length.** Stream averaged 143 characters (longest 285), LangChain 161 (389), eve 167 (403). No reply came near the cap.

## Setup

| | |
| --- | --- |
| Server | Nebius `computeinstance-e07g4v7ncq7y7azt4f`, eu-south1, cpu-d3 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04 |
| Clients | GCP e2-small, Debian 12, us-west2-a and europe-west4-a, on a network of their own with SSH only through IAP (deleted after the run) |
| Model | OpenAI `gpt-6-luna`, temperature 0, max output 512, reasoning effort none (Stream: low on the reply to a tool result, see above) |
| Embeddings | OpenAI `text-embedding-3-small` (LangChain, eve) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `f1bfd34baaee35736abb9b8575000fe6239e80b9` (main, which includes #2990), Docker 29.1.3, Postgres 19, Redis 7; Go SDK `v0.6.1-0.20261203213823-f1bfd34baaee` |
| LangChain | langchain 1.5.2, langchain-openai 1.8.6, langgraph 1.2.25, langgraph-api 0.19.3, langgraph-cli 0.4.45, Python 3.12.3 |
| eve | eve 1.7.0, ai 7.0.188, @ai-sdk/openai 4.0.128, Node 24.11.1 |
| Code | agents-benchmarks `9cb6fcb` |
| Times (UTC) | us-west2 21:49:33 to 21:56:19, europe-west4 21:58:08 to 22:03:48, baseline 22:05:00 to 22:05:48 |

Commands, from `chat-latency/`:

```bash
VA_COMMIT=f1bfd34baaee35736abb9b8575000fe6239e80b9 infra/setup-server.sh
infra/gcp-create.sh
REPORT_DATE=2026-12-03-gpt-6-luna infra/run-bench.sh   # per region: chatbench rtt, run, rtt; then chatbench direct on the VM
infra/gcp-delete.sh
```

## Raw results

- `us-west2.jsonl`, `europe-west4.jsonl`: one line per request, with the reply, timings and answer check.
- `direct.jsonl`: the model-only baseline.
- `rtt-<region>-before.json`, `rtt-<region>-after.json`: every probe.
- `run-<region>.log`: the clients' output.
- `tables.md`: what `chatbench report` prints from these files. Its RTT table lists the "after" files first.
