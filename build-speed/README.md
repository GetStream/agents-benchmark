# Build speed

How long Gemini 4 Neon High (`gemini-4-neon-high`) in headless Cursor takes to build the same Kitebase support agent (Go backend, React web app and SwiftUI iOS app matching `DESIGN.md`) with Stream Agents, LangChain and Vercel eve, until the acceptance suite passes.

## What each run gets

A fresh directory under `/Users/Shared/agents-bench/runs/<framework>-<n>/project`, with no `AGENTS.md`, `CLAUDE.md`, `.cursor` or `.git` in it or any parent:

- `TASK.md`, `DESIGN.md` and `design/` mockups (identical for all three), plus `FRAMEWORK.md` from `frameworks/`: the framework's public docs links, nothing else.
- `knowledge/`, `skills/`, `fixtures/` from `shared/`, `public/sample-questions.yaml` (three examples, none in the held-out set) and `bin/orders-api`.
- `acceptance/run.sh`, a wrapper around the harness installed in `/Users/Shared/agents-bench/harness`. `shared/questions.yaml` is never copied into the build.
- `.env` with `OPENAI_API_KEY`, plus a dedicated Stream app's key and secret for Stream.

The agent runs with an empty `HOME` (no user skills, rules or CLI logins), a minimal `PATH`, the fixed prompt in `PROMPT.txt`, `--force`, and a 3-hour cap. Every run uses OpenAI `gpt-6-luna` for the agent it builds.

## Acceptance

`acceptance/run.sh` starts the orders API and the build's `start.sh` on ports of the run's own, then:

- **Go** (`acceptance/backend`): the 22 held-out questions against `POST /chat`, with tool calls checked against the orders API's own log.
- **Playwright** (`acceptance/web`): questions `k01`, `t01` and `s01` in the React app.
- **XCUITest** (`acceptance/ios`): the same three in the iOS app, built from the build's `KitebaseSupport` scheme on the run's own simulator.

Failures name the question id, category and kind of check, never the question or the expected strings. The clock stops at the end of the first attempt that passes. Transcripts are audited for reads of the held-out set or the harness (`audit` in `timing.json`).

## Running

```bash
./setup.sh                                  # once: installs the harness and builds the XCUITest runner
# fill /Users/Shared/agents-bench/secrets.env: CURSOR_API_KEY, OPENAI_API_KEY, STREAM_API_KEY, STREAM_API_SECRET
MODEL=gemini-4-neon-high ./run.sh stream 1  # one run; results in runs/stream-1/
MODEL=gemini-4-neon-high ./run-all.sh 1 3   # 3 waves (all 3 frameworks in parallel per wave)
./record.sh                                 # videos of each framework's median run, in videos/
```

Each run writes `runs/<framework>-<n>/`: `timing.json` (wall and build minutes, attempts, agent messages, tool calls, usage and cost when the CLI reports them, pass/fail, timeout), `attempts.jsonl`, the transcript and the generated code, with secrets redacted.
