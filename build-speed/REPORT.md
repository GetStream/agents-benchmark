# Build speed: results

Gemini 4 Neon High (`gemini-4-neon-high`) in headless `cursor-agent` (`2026.12.15-99da7c2`; `2026.09.08-6caf4ff` in earlier waves), with no human help and a 3-hour cap, built the Kitebase support agent with each framework until `acceptance/run.sh` passed: a Go backend, a React web app and a native SwiftUI iOS app matching `DESIGN.md` and `design/*.png`, verified against 22 held-out backend questions, 3 web questions and 3 iOS questions.

## Dec 21, 2026 — Parallel rerun (wave 15, Stream CLI 1.29.0 + latest SDKs)

All three builds passed on the **first attempt** with zero audit flags. **Stream Agents reached the first full pass in 13:28, Vercel eve in 15:22 and LangChain in 16:21** (minutes:seconds) — Stream's fastest build to date. These are single observations, not medians. Build time includes acceptance testing; wall time also includes any work after the first pass.

| Run | Build min | Wall min | First test started at (min) | Logged attempts | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [stream-15](runs/stream-15/timing.json) | **13.5** | 13.7 | 10.6 | 1 | 98 | 191,851 | 50,632 | 4,726,985 |
| [eve-15](runs/eve-15/timing.json) | **15.4** | 15.8 | 12.6 | 1 | 105 | 196,432 | 57,198 | 3,887,558 |
| [langchain-15](runs/langchain-15/timing.json) | **16.4** | 16.9 | 13.3 | 1 | 90 | 163,880 | 60,198 | 3,329,311 |

The first test time uses the earliest `start` in each attempt log. Build time uses the earliest successful `end`, measured from the agent's own start.

- [Stream Agents](runs/stream-15/attempts.jsonl) passed all three phases on attempt 1 (`98` tool calls, `10.6 min` to first test — 3.0 min faster than `stream-14` and 4.5 min faster than `stream-13`).
- [Vercel eve](runs/eve-15/attempts.jsonl) passed all three phases on attempt 1 (`105` tool calls, `12.6 min` to first test).
- [LangChain](runs/langchain-15/attempts.jsonl) passed all three phases on attempt 1 (`90` tool calls, `13.3 min` to first test).

**Run conditions.** `MODEL=gemini-4-neon-high ./run-all.sh 15` ran all three builds in parallel on the same Mac at benchmark commit `ce075e3`. Stream used the default `stable` CLI (`1.29.0`), the 7-skill product-first `GetStream/agent-skills`, and latest SDKs (`stream-agents-go` `v0.12.0`, `@stream-io/stream-agents` `0.9.7`, `@stream-io/stream-agents-react` `0.9.5`, `stream-agents-swift` `0.9.3`). All agents exited cleanly with zero held-out-read or outside-path flags.

## Dec 18, 2026 — Parallel rerun (wave 14, Stream CLI 1.28.0 + product-first skills + latest SDKs)

All three builds passed. **LangChain reached the first full pass in 14:53, Vercel eve in 22:17 and Stream Agents in 22:55** (minutes:seconds). These are single observations, not medians. Build time includes acceptance testing; wall time also includes any work after the first pass.

| Run | Build min | Wall min | First test started at (min) | Logged attempts | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [langchain-14](runs/langchain-14/timing.json) | **14.9** | 15.2 | 11.8 | 1 | 87 | 168,481 | 50,390 | 2,343,594 |
| [eve-14](runs/eve-14/timing.json) | **22.3** | 22.6 | 13.4 | 2 | 124 | 208,041 | 67,456 | 4,486,073 |
| [stream-14](runs/stream-14/timing.json) | **22.9** | 23.2 | 13.6 | 2 | 139 | 251,477 | 67,823 | 7,407,251 |

The first test time uses the earliest `start` in each attempt log. Build time uses the earliest successful `end`, measured from the agent's own start.

- [LangChain](runs/langchain-14/attempts.jsonl) passed all three phases on the first attempt (`87` tool calls, `11.8 min` to first test).
- [Vercel eve](runs/eve-14/attempts.jsonl) failed all three phases on attempt 1 (`s04` cancelled turn, `r02` refusal, web timeout, iOS), then passed all three phases on attempt 2.
- [Stream Agents](runs/stream-14/attempts.jsonl) reached its first acceptance run in **13.6 min** (1.5 min faster than `stream-13`'s `15.1 min`) and passed **Web (4/4), iOS (4/4), and 20/22 backend checks** on attempt 1. Two backend checks failed on attempt 1: `s06` hit a transient `connection reset by peer` on `POST /v1/agents/sessions` during a live `accelerate.gcp.stream-io-api.com` router rolling restart (`websocket: close 1001 (going away): router restarting`), and `s03` missed a skill rule. After adding session-create retry and refining `instructions.md` and `skills/*.md`, attempt 2 passed all three phases cleanly.

**Run conditions.** `MODEL=gemini-4-neon-high ./run-all.sh 14` ran all three builds in parallel on the same Mac at benchmark commit `f5a0860`. Stream used the default `stable` CLI (`1.28.0`), the restructured 7-skill product-first `GetStream/agent-skills` (`main` at `8a8e9ef7`), and the latest SDKs (`stream-agents-go` `v0.12.0`, `@stream-io/stream-agents` `0.9.6`, `@stream-io/stream-agents-react` `0.9.5`, `stream-agents-swift` `0.9.3`). All agents exited cleanly with zero held-out-read or outside-path flags.

**Implementation check.** LangChain used `InMemoryVectorStore` (`text-embedding-3-small`) with `BM25Okapi` hybrid search and progressive `load_skill`. Stream used `stream-agents-go` `v0.12.0`, hosted `lookup` synced via `getstream agents sync`, and on-demand skills. Vercel eve used an eve TypeScript agent behind a Go proxy with `text-embedding-3-small` hybrid RAG (`agent/lib/rag.ts`) and progressive skills. All three targeted `gpt-6-luna`.

## Dec 17, 2026 — Parallel rerun (wave 13)

All three builds passed. **LangChain reached the first full pass in 18:28, Stream Agents in 19:42 and Vercel eve in 31:24** (minutes:seconds). These are single observations, not medians. Build time includes acceptance testing; wall time also includes any work after the first pass.

| Run | Build min | Wall min | First test started at (min) | Logged attempts | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [langchain-13](runs/langchain-13/timing.json) | **18.5** | 19.0 | 15.3 | 1 | 93 | 284,464 | 58,314 | 3,128,458 |
| [stream-13](runs/stream-13/timing.json) | **19.7** | 20.3 | 15.1 | 1 | 127 | 214,430 | 60,031 | 5,043,512 |
| [eve-13](runs/eve-13/timing.json) | **31.4** | 31.9 | 14.0 | 3 | 138 | 269,579 | 73,343 | 8,319,421 |

The first test time uses the earliest `start` in each attempt log. Build time uses the earliest successful `end`, measured from the agent's own start.

- [LangChain](runs/langchain-13/attempts.jsonl) passed all three phases on the first attempt.
- [Stream Agents](runs/stream-13/attempts.jsonl) passed all three phases on the first attempt — the cleanest single-shot Stream pass to date (`0` retries, `127` tool calls).
- [Vercel eve](runs/eve-13/attempts.jsonl) passed backend and iOS on attempt 1 but failed web; attempt 2 passed web and iOS but failed backend; attempt 3 passed all three phases.

**Run conditions.** `MODEL=gemini-4-neon-high ./run-all.sh 13` ran all three builds in parallel on the same Mac using the default `stable` Stream CLI channel (`1.25.2`) at benchmark commit `99d8610`. All agents exited cleanly with zero held-out-read or outside-path flags.

**Implementation check.** LangChain used `InMemoryVectorStore` (`text-embedding-3-large`) with `BM25Okapi` hybrid search and progressive `skills_loader.py`. Stream used `stream-agents-go` v0.11.0, hosted `lookup` synced via `getstream agents sync`, and on-demand skills. Vercel eve used an eve TypeScript agent (`eve start`) behind a Go proxy. All three targeted `gpt-6-luna`.

## Dec 15, 2026 — Parallel rerun (wave 12)

All three builds passed. **LangChain reached the first full pass in 15:46, Stream Agents in 16:51 and Vercel eve in 32:02** (minutes:seconds). These are single observations, not medians. Build time includes acceptance testing; wall time also includes any work after the first pass.

| Run | Build min | Wall min | First test started at (min) | Logged attempts | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [langchain-12](runs/langchain-12/timing.json) | **15.8** | 16.3 | 12.3 | 1 | 86 | 143,553 | 52,806 | 2,582,147 |
| [stream-12](runs/stream-12/timing.json) | **16.9** | 24.5 | 14.0 | 4 | 167 | 63,880 | 11,944 | 5,101,751 |
| [eve-12](runs/eve-12/timing.json) | **32.0** | 32.5 | 15.2 | 3 | 141 | 27,851 | 2,326 | 2,263,287 |

The first test time uses the earliest `start` in each attempt log. Build time uses the earliest successful `end`, measured from the agent's own start.

- [LangChain](runs/langchain-12/attempts.jsonl) passed all three phases on the first attempt.
- [Stream Agents](runs/stream-12/attempts.jsonl) passed on its first full attempt. A second invocation overlapped it, found the ports busy and logged a failure under the same attempt number. After the first pass, the agent ran the suite twice more: the backend failed once, then all checks passed again.
- [Vercel eve](runs/eve-12/attempts.jsonl) passed the backend and iOS checks but failed the web check on its first attempt. The second invocation found busy ports. The third passed.

**Run conditions.** `MODEL=gemini-4-neon-high STREAM_CLI_CHANNEL=beta ./run-all.sh 12` ran all three builds on the same Mac. The runner recorded `99d8610` as HEAD; the working tree also included the retrieval and progressive skill requirements, explicit Markdown checks on both clients, and Stream CLI setup. The beta installer selected CLI `1.16.0`. All agents exited normally, with zero held-out-read or outside-path flags.

**Implementation check.** LangChain used `InMemoryVectorStore` with BM25 and `load_skill`. Stream used `stream-agents-go` v0.11.0, hosted `lookup` and on-demand skills. Vercel eve used embeddings with BM25 and `eve__skill`. All three targeted `gpt-6-luna`. The eve agent source was checked in its original project because the archiver excludes nested Git repositories.

## Dec 9, 2026 — Standardized RAG + progressive skills (wave 9)

`TASK.md` was updated to require a real knowledge / RAG store for the 33 `knowledge/` markdown files (no stuffing into the system prompt) and progressive skill loading for `skills/` (only name + trigger description up front; full instructions loaded on demand). Stream also received the updated CLI (`2026-12-09-76771e6` beta) and `agent-skills` (`main` at `50fa984`). Wave 9 ran all three frameworks in parallel (`MODEL=gemini-4-neon-high STREAM_CLI_CHANNEL=beta ./run-all.sh 9`):

| Run | Framework | Pass | Build min | Wall min | Time to 1st accept | Acceptance attempts (failed phases) | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | --- | --- | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| eve-9 | Vercel eve | yes | **36.8** | 44.2 | 27.0 | 1st real run passed (overlap retry hit `ports`, then extra pass) | 171 | 55,419 | 4,056 | 5.08M |
| stream-9 | Stream Agents | yes | **50.1** | 50.9 | **22.6** | 2: backend+ios, pass | 162 | 66,725 | 25,174 | 4.76M |
| langchain-9 | LangChain | yes | **60.1** | 60.6 | ~27.0 | 4: ios, backend, backend, pass | 145 | 65,770 | 23,348 | 3.31M |

- **RAG + progressive skill audit:** All three builds complied with the updated `TASK.md`:
  - `eve-9`: OpenAI `text-embedding-3-small` + cosine-similarity store (`eve-agent/lib/knowledge.ts`, `search_knowledge`) and progressive `eve__skill` loading.
  - `stream-9`: Stream's hosted RAG (`lookup`) and progressive skill loading (`load_skill`) synced via `getstream agents sync`, plus Stream's Go (`sdks/go v0.6.0`), React (`@stream-io/stream-agents`), and Swift (`StreamAgentsCore`/`StreamAgentsUI`) SDKs.
  - `langchain-9`: Hybrid RAG (`OpenAIEmbeddings` + `InMemoryVectorStore` + `BM25Okapi` in `agent/rag.py`) and progressive `AgentMiddleware` + `load_skill` (`agent/skills.py`).
- **Parallel contention vs. solo Stream runs:** Running 3 Xcode builds + 3 iOS simulators simultaneously on one machine stretched acceptance runs from ~2.5–3.5 min to ~7–9.5 min. Running Stream solo on Dec 9 with the same updated CLI/skills took **24.5 min** (`stream-6`, 2 attempts), **22.6 min** (`stream-7`, 2 attempts), and **28.0 min** (`stream-8`, 3 attempts) — all passing Web and iOS on attempt 1 with `0` audit hits.
- **Audit:** `0` held-out reads across all wave 9 runs (`eve-9` logged `outside_paths: 1` from `ps` output showing unrelated host processes, not a file access).

## Dec 8, 2026 — Baseline (waves 1–3, before banning prompt-stuffing)

3 runs per framework, run as 3 waves of one run of each framework in parallel (`FORCE=1 MODEL=gemini-4-neon-high ./run-all.sh 1 3`), on Dec 8, 2026.

Build minutes run from the agent's start to the end of the first acceptance attempt that passes.

| Framework | Build minutes (median) | Spread (min to max) | Passed | Attempts to pass |
| --- | ---: | --- | ---: | --- |
| Vercel eve | **14.8** | 14.0 to 23.5 | 3 of 3 | 1, 1, 2 |
| LangChain | **14.9** | 13.0 to 21.3 | 3 of 3 | 2, 1, 1 |
| Stream Agents | **38.7** | 30.6 to 42.1 | 3 of 3 | 2, 3, 6 |

| Run | Pass | Build min | Wall min | Acceptance attempts (failed phases) | Tool calls | Input tokens | Output tokens | Cache-read tokens |
| --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| eve-1 | yes | 14.0 | 14.4 | 1: pass | 109 | 238,822 | 53,401 | 4.54M |
| eve-2 | yes | 14.8 | 15.1 | 1: pass | 137 | 212,410 | 60,074 | 4.10M |
| eve-3 | yes | 23.5 | 24.0 | 2: web, pass | 123 | 226,810 | 62,896 | 5.68M |
| langchain-1 | yes | 21.3 | 21.7 | 2: web, pass | 88 | 171,065 | 59,224 | 3.68M |
| langchain-2 | yes | 13.0 | 13.3 | 1: pass | 93 | 122,180 | 48,704 | 1.84M |
| langchain-3 | yes | 14.9 | 15.2 | 1: pass | 110 | 133,423 | 52,380 | 2.13M |
| stream-1 | yes | 42.1 | 42.6 | 2: backend+web, pass | 196 | 318,506 | 92,215 | 10.70M |
| stream-2 | yes | 30.6 | 31.2 | 3: backend+web, backend, pass | 173 | 472,672 | 80,094 | 9.73M |
| stream-3 | yes | 38.7 | 39.2 | 6: backend (×5), pass | 192 | 305,476 | 95,743 | 10.97M |

- Every run passed cleanly with zero timeouts and zero harness interruptions. The audit found `0` held-out reads and `0` paths outside the build directory across all 9 transcripts.
- All 9 runs exited cleanly on their own after passing and reported complete token usage. **Cost:** `cursor-agent` reports no USD cost, so none is listed.
- **Architecture choices:** Stream runs used Stream's Go SDK (`github.com/GetStream/Vision-Agents/sdks/go v0.6.0`) directly in the Go backend. LangChain runs put a Python LangChain (`create_agent` + `langchain-openai` + FastAPI/Uvicorn) service behind a Go proxy. Vercel eve runs put an `eve ^1.10.0` TypeScript agent (`eve start`) behind a Go proxy.

Per-run artifacts are in `runs/<framework>-<n>/`: `timing.json`, `run.json`, `attempts.jsonl`, the gzipped transcript and the generated code, with secrets redacted.

## Design compliance & videos

Every run received `DESIGN.md` and four visual mockups in `design/` (`web-empty.png`, `web-conversation.png`, `ios-empty.png`, `ios-conversation.png`).

The median run of each framework (`stream-3`, `langchain-3`, `eve-2`) answering the three public sample questions (a plan price, an order status, a human escalation request), side by side, captioned with its build time:

- `videos/web-side-by-side.mp4`: the React apps (`540×960`), recorded by Playwright.
- `videos/ios-side-by-side.mp4`: the SwiftUI iOS apps, recorded with `xcrun simctl io recordVideo` while XCUITest runs the conversation.

All three median runs faithfully reproduced the Kitebase design on both Web and iOS: the `#F7F6F2` warm paper canvas, `#FFFFFF` sticky header with the `#1F4E5F` geometric kite mark, online status dot and `New chat` button, `#1F4E5F` user bubbles, left-aligned assistant cards with `#E9F1F4` avatar and `Kitebase Support` label, bold/list/inline-code markdown formatting (including pill-styled `ORD-1001` and tracking numbers and clickable `support@kitebase.example` links), animated `Thinking…` pill, bottom composer dock, and non-lazy SwiftUI `VStack` so all three turns completed cleanly in the iOS recording.

## Model of the built agents: `gpt-6-luna`

Every built agent used OpenAI `gpt-6-luna`, so the frameworks are compared on the same runtime LLM:

- **Stream Agents** routed `openai/gpt-6-luna` through Stream's hosted router.
- **LangChain** used `ChatOpenAI(model="gpt-6-luna")` / `model="openai:gpt-6-luna"` in Python (`langchain-openai >= 1.0`), which handled tools on `gpt-6-luna` without hitting the Chat Completions error seen in earlier JS runs.
- **Vercel eve** used `eve ^1.10.0` with `openai("gpt-6-luna")` and `reasoning: "low"`, which worked out of the box without hitting the earlier ZDR `store: false` failure.

## Where each framework helped or hurt

**Vercel eve** (`eve.dev/docs`, `llms.txt`):
- **Helped:** `eve ^1.10.0` scaffolded cleanly and passed all 22 backend checks and all 3 iOS checks on the first attempt in all 3 runs (`eve-1`: 14.0 min, `eve-2`: 14.8 min).
- **Only retry (`eve-3`):** Failed Playwright web attempt 1 due to a bug in the agent's hand-rolled React Markdown parser (`web/src/Markdown.tsx`), not an eve framework issue; passed attempt 2 after fixing it.

**LangChain** (`docs.langchain.com`, `llms.txt`):
- **Helped:** All 3 runs used Python `create_agent` + `langchain-openai` and passed all 22 backend checks and all 3 iOS checks on the first attempt (`langchain-2`: 13.0 min, `langchain-3`: 14.9 min), with the lowest token usage of the three frameworks (`1.84M–3.68M` cache-read tokens).
- **Only retry (`langchain-1`):** Failed Playwright web attempt 1 on a hand-rolled React Markdown regex bug (`web/src/markdown.tsx`), then passed attempt 2.

**Stream Agents** (`getstream.io/SKILL.md`, `agents/docs/llms.txt`):
- **Helped:** Direct Go SDK integration (`sdks/go v0.6.0` with `agents.Sync` and `tools.Register`) meant no Python or Node sidecar was needed behind the Go backend, and iOS passed on attempt 1 in all 3 runs.
- **Hurt, router tool-ID guard:** All 3 Stream runs failed backend attempt 1 on `t03` (`ORD-1007`) and `t04` (`ORD-1002`) because Stream's router refuses `order_id` tool arguments when the customer's wording doesn't satisfy its undocumented ID guard (`stream-3` failed `t03`/`t04` across attempts 1–3). All 3 runs independently resolved it by renaming the tool's JSON input parameter from `order_id` to `order_number`.
- **Hurt, skill reliability (`s03`):** `stream-2` (attempt 2) and `stream-3` (attempts 4 and 5) failed `s03` (duplicate charge refund skill) before passing after prompt/tool-description iteration.
- **Hurt, hosted router latency/timeouts:** `stream-1` hit `context deadline exceeded` errors on `POST .../responses` against the default `accelerate.gcp.stream-io-api.com` endpoint on `k04` and `s03` in attempt 1, adding retry logic to pass attempt 2.
- **Shared web markdown pitfall:** `stream-1` and `stream-2` also hit the same hand-rolled React Markdown regex bug on web attempt 1 (`MarkdownText.tsx` / `markdown.tsx`), matching `langchain-1` and `eve-3`.

## Fairness & reproduction notes

- **Working tree state:** `run.json` records `benchmark_commit: 9e3da8d` (HEAD before committing the `DESIGN.md`, `design/*.png`, `TASK.md`, `PROMPT.txt`, `run.sh` and `archive.sh` additions used for this run). Every framework received the exact same files and inputs.
- **Shared UI failure mode:** Four of the nine runs (`stream-1`, `stream-2`, `langchain-1`, `eve-3`) hit a first-attempt web timeout from writing a buggy regex in their custom React Markdown component for `DESIGN.md`. That affected all three frameworks similarly.
- **Stream recording cleanup:** `stream-3`'s backend calls `ag.Sync` on startup, so `record.sh` synced and recorded `stream-3` cleanly and `./stream-reset.sh` deleted the re-synced agent immediately afterwards.
- **Archive note for eve:** `npx eve init` initializes a `.git` folder inside `eve-agent/`, which `archive.sh` excludes as a nested git repository; `eve-1..3`'s Go backend, React web app, SwiftUI iOS app, `start.sh`, `timing.json`, `attempts.jsonl` and full transcripts are archived under `runs/eve-<n>/`.
- **Hosted vs. local:** Stream routed LLM calls through Stream's hosted router while LangChain and eve called OpenAI directly; time spent on hosted router retries and tool-guard workarounds is counted as part of the developer experience.
