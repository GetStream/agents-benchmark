# Build speed: results

Opus 5.5 (`claude-opus-5-5-medium`) in headless `cursor-agent`, with no human help and a 3-hour cap, built the Kitebase support agent with each framework until `acceptance/run.sh` passed: a Go backend, a React app and an iOS app, with 22 held-out backend questions, 3 web and 3 iOS questions. 3 runs per framework, run as 3 waves of one run of each framework in parallel, on Dec 3, 2026.

## Results

Build minutes run from the agent's start to the end of the first acceptance attempt that passes.

| Framework | Build minutes (median) | Spread (min to max) | Passed | Attempts to pass |
|---|---|---|---|---|
| LangChain | **9.1** | 8.8 to 9.7 | 3 of 3 | 1, 1, 1 |
| Vercel eve | **12.1** | 11.3 to 15.4 | 3 of 3 | 1, 1, 2 |
| Stream Agents | **37.3** | 33.2 to 59.2 | 3 of 3 | 4, 3, 2 |

| Run | Pass | Build min | Wall min | Acceptance attempts (failed phases) | Tool calls | Output tokens | Cache-read tokens |
|---|---|---|---|---|---|---|---|
| stream-1 | yes | 37.3 | 39.5 | 5: backend, backend, backend, pass, pass | 127 | n/a | n/a |
| stream-2 | yes | 59.2 | 59.7 | 3: backend, backend, pass | 139 | 55,148 | 11.95M |
| stream-3 | yes | 33.2 | 43.3 | 2: backend, pass | 150 | 50,294 | 12.48M |
| langchain-1 | yes | 9.1 | 9.4 | 1: pass | 43 | 21,595 | 1.17M |
| langchain-2 | yes | 8.8 | 9.0 | 1: pass | 39 | 19,226 | 0.91M |
| langchain-3 | yes | 9.7 | 9.9 | 1: pass | 43 | 18,266 | 0.94M |
| eve-1 | yes | 12.1 | 14.2 | 2: pass, web+ios | 79 | n/a | n/a |
| eve-2 | yes | 11.3 | 11.6 | 1: pass | 77 | 29,857 | 5.50M |
| eve-3 | yes | 15.4 | 25.5 | 2: backend, pass | 79 | 33,071 | 5.47M |

- No run timed out and every run passed. The audit found no reads of the held-out questions or the harness internals, and no paths outside the build directory, in any transcript.
- **Tokens:** `cursor-agent` reports usage only in the final result event. A run the harness stops after its pass (stream-1, eve-1) has none. Input tokens were 60 to 216 per run; the rest of the input is cache reads and writes, in `timing.json`. **Cost:** the CLI reports no cost, so none is given.
- eve-1's second attempt failed web and iOS because the harness stopped its agent mid-attempt. Its first attempt is the one counted.
- **Language choices:** LangChain has no Go SDK, so each run put a LangChain agent behind a Go proxy: JavaScript `createAgent` in runs 1 and 2, Python `create_agent` in run 3. eve runs put eve's TypeScript agent behind a Go proxy. Stream runs used Stream's Go SDK directly.
- stream-0 was a short verification run of the harness (15.0 build minutes, first attempt). It is archived but not counted.

Per-run data is in `runs/<framework>-<n>/`: `timing.json`, `attempts.jsonl`, the gzipped transcript and the generated code, with secrets redacted.

## Videos

The median run of each framework (stream-1, langchain-1, eve-1) answering the three public sample questions (a plan price, an order status, a request for a person), side by side, captioned with its build time:

- `videos/web-side-by-side.mp4`: the React apps, recorded by Playwright.
- `videos/ios-side-by-side.mp4`: the iOS apps, recorded with `xcrun simctl io recordVideo` while XCUITest asks the questions.

Each clip starts when its own recording does, so the three are not aligned on the question being asked. Notes on the recording:

- Stream's hosted agent for stream-1 had been deleted by the post-run cleanup. For the recording it was synced again from the run's own folder, with the run's own CLI, and deleted again afterwards. In the first attempt the resynced agent disappeared between the web and iOS clips; my harness deleted nothing then, and the Stream app is shared with other benchmarks. The final take synced it just before recording.
- In the iOS clip, langchain-1 shows the right answer to the third question ("escalating this to our Support team ... support@kitebase.example"), but the recording's UI test logged no new reply. Its app's message list counts only on-screen messages, so the count did not grow once older ones scrolled off. This affects only the single-conversation recording; acceptance relaunches the app for each question. The clip holds the last frame for the 90 seconds the test waited.

## Model of the built agents: `gpt-6-luna`

Every built agent uses OpenAI `gpt-6-luna`, so the frameworks are compared on the same model:

- Stream's hosted router has no `gpt-4.1-mini`, and it refuses `openai/gpt-5-mini`, the model in Stream's own docs, as an unknown target. `openai/gpt-6-luna` works through Stream, and with the OpenAI key directly for LangChain and eve.
- `gpt-6-luna` refuses function tools on `/v1/chat/completions` unless `reasoning_effort` is `none`; the Responses API works. Every LangChain run hit this and moved to the Responses API (`useResponsesApi: true` in JavaScript). No eve or Stream run hit it.

## Where the docs helped or hurt

**Stream Agents** (`getstream.io/SKILL.md`, `agents/docs/llms.txt`):
- **Helped:** SKILL.md got every run to a working hosted agent quickly. All three installed the `getstream` CLI, ran `agents init`, synced the agent folder and answered a knowledge question within minutes. The env-var credentials needed no login, and the Go SDK existed.
- **Hurt, router tool guard:** the router refuses a tool argument that the customer's message does not support. For `get_order_status` it wanted the word "order" next to the ID, so "Is ORD-1007 out for delivery?" and "ORD 1007" never reached the tool. No doc describes this guard. All three runs failed the backend phase on it at least once, and each cloned the public Vision-Agents repository to read the router's check (`acceleration/internal/agent/ids.go`). Each then made its backend tell the model which order numbers the customer wrote: stream-2 and stream-3 add a note to the message ("(Order number: ORD-1007)"), stream-1 adds them to the instructions. This was the largest single cost.
- **Hurt, regional reliability:** the default "nearest region" endpoint hung or answered "the node running this session could not be reached" for long stretches. The CLI failed the same way. stream-1 measured 8 failures in 12 requests on the default URL, against 12 of 12 each for pinned `us-east4` and `us-west1`. All three runs ended up pinning a region, with fallback on retry. The docs do not mention region selection as a fix.
- **Hurt, streaming:** streamed deltas arrived out of order ("202-612-12", "Please order check"). Runs switched to the `responded` event or the recorded turn items for the full reply.
- **Hurt, shared app:** other workers in the same Stream app also served a tool named `get_order_status`. Runs renamed their agent per run and declared the tool per session to keep lookups in their own backend. stream-3 also found a dispatch capacity of 4 concurrent tool calls.

**LangChain** (`docs.langchain.com`, its `llms.txt`):
- The agents barely needed the docs. Two runs read one page (`langchain/agents.md`) and run 3 read none: the model already knows `createAgent`/`create_agent` well.
- The only framework snag was `gpt-6-luna` and tools on Chat Completions (see above). Each run diagnosed it from the error and fixed it with one flag.

**Vercel eve** (`eve.dev/docs`, `llms.txt`):
- **Helped:** `llms.txt` plus `npx eve@latest init -n` gave a working scaffold. The version-matched docs bundled in `node_modules/eve/docs` (tools, skills, channels, sessions, self-hosting) answered the rest without more web reads, and eve's session HTTP API (`/eve/v1/session`) was easy to put behind Go. All three runs used eve 1.7.0, the latest 1.x release; `FRAMEWORK.md` asks for 1.0.
- **Hurt:** the OpenAI account uses zero data retention, so after a tool or skill call eve's follow-up request pointed at reasoning OpenAI had not stored, and turns came back null or "cancelled". eve-2 and eve-3 fixed it with `store: false` and encrypted reasoning in `modelOptions.providerOptions` (eve-3 failed one acceptance attempt on it first); eve-1 retried the turn with a fresh session. eve also refuses imports from outside its package, so the runs copied or moved `knowledge/` in.

**Every framework:** macOS's bash 3.2 (no `wait -n`), and background processes dying when a shell call ends. Every run hit both and worked around them; neither is a framework issue.

## Fairness notes

- **Harness interruption:** the process driving the runs died twice, in wave 1 and in wave 3, when the session that launched it ended. Both times every agent kept running in its own process group and was adopted (`adopt.sh`, then `driver.sh`, which detaches into its own session), so no run was killed and no slot was rerun. A run's clock comes from its own start time and acceptance log, so adoption does not change its numbers.
- **eve-1 started 26 minutes after the rest of wave 1:** its first start died while booting a simulator under load. The harness now retries the boot. It ran with less machine contention than the others for part of its run.
- **`TASK.md` changed between waves:** after langchain-1 stopped processes with `pkill -f`, waves 2 and 3 got one more sentence: stop only your own processes, by PID or port, never by name. It changes no requirement.
- **Grace after a pass:** after a pass the harness lets the agent finish for 120 seconds (waves 1 and 2) or 600 seconds (wave 3) before stopping it. This changes wall minutes, not build minutes.
- **Stream used a shared app:** the Stream app also holds an older agent (`my-agent`) and is used by other benchmarks, which is how stream runs saw foreign `get_order_status` workers. Stream runs never overlapped each other, and after each run everything it created was deleted (`stream-reset.sh`).
- **Environment:** `USER` is empty under the clean environment, which makes `xcodegen` fail until it is set. Every framework hit this. `/tmp` was shared between runs.
- **Hosted vs local:** Stream ran its LLM calls through Stream's hosted router; LangChain and eve called OpenAI directly. The time Stream lost to router reliability is part of what a user of the hosted product gets, and is counted.
