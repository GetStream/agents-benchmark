# Build speed: results

Gemini 4 Neon High (`gemini-4-neon-high`) in headless `cursor-agent` (`2026.09.08-6caf4ff`), with no human help and a 3-hour cap, built the Kitebase support agent with each framework until `acceptance/run.sh` passed: a Go backend, a React web app and a native SwiftUI iOS app matching `DESIGN.md` and `design/*.png`, verified against 22 held-out backend questions, 3 web questions and 3 iOS questions. 3 runs per framework, run as 3 waves of one run of each framework in parallel (`FORCE=1 MODEL=gemini-4-neon-high ./run-all.sh 1 3`), on Dec 8, 2026.

## Results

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
