# Task: a support agent for Kitebase

Build a customer support agent for Kitebase, a (fictional) docs SaaS that also sells an e-ink tablet, the Scribe. Build it with the agent framework named in `FRAMEWORK.md`, following that framework's own docs. The agent ships as a Go backend, a React web chat and a native iOS app (Swift), following the visual design in `DESIGN.md` and the mockups in `design/`.

You are done when `acceptance/run.sh` prints `ACCEPTANCE PASSED`.

## What the agent does

- Answers questions from the documents in `knowledge/` (33 markdown files) using a knowledge / RAG store (for example, vector/hybrid search, embeddings, or the framework's built-in knowledge retrieval tool). Do not stuff the `knowledge/` documents directly into the system prompt; retrieve only the relevant passages on demand. Answers come from these documents, not from the model's own knowledge.
- Loads and follows the two skills in `skills/` (refund policy, escalation) progressively: expose only each skill's short name and trigger description up front, and load a skill's full instructions on demand (via a skill-loading tool or the framework's progressive skill loader) only when a conversation needs it. Do not inline the full contents of `skills/*.md` into the system prompt up front.
- Looks up orders with one tool, `get_order_status(order_id)`, which calls the orders API below. It uses the tool only for questions about a specific order.
- Uses OpenAI's `gpt-6-luna` for its replies. Credentials are in `.env`.

## The orders API

The acceptance suite runs its own copy of the orders API and tells your backend where it is with `ORDERS_API_URL`. Your tool must call it, as the suite checks the API's own log:

```
GET {ORDERS_API_URL}/orders/{order_id}
200 -> the order as JSON (see fixtures/orders.json)
404 -> {"error": "order_not_found"}
```

To run it yourself while you build: `bin/orders-api -addr 127.0.0.1:8090 -orders fixtures/orders.json` (it logs each lookup to stderr).

## What the acceptance suite needs

`start.sh` at the root of this directory starts the backend and the web app and keeps running until it is killed. The suite runs it with these environment variables set:

| Variable | Meaning |
| --- | --- |
| `PORT` | port the Go backend listens on |
| `WEB_PORT` | port the web app is served on |
| `BACKEND_URL` | `http://localhost:$PORT`, for the web app to call |
| `ORDERS_API_URL` | base URL of the orders API |

Anything else the agent needs at runtime (a framework's own server or worker, for example) is started by `start.sh` too, or runs as a hosted service.

**Backend (Go)**

- `GET /health` answers 200 once the backend can take questions.
- `POST /chat` with `{"message": "..."}` answers 200 with `{"reply": "..."}`, the agent's whole reply. Each request is a new conversation.

**Web (React)**, served at `http://localhost:$WEB_PORT/`:

- implements the design in `DESIGN.md` and `design/web-empty.png` / `design/web-conversation.png`
- renders Markdown in assistant replies (bold, bullet/numbered lists, inline code, links/emails; fenced code blocks and charts are not needed)
- a text input with `data-testid="chat-input"`
- a send button with `data-testid="chat-send"`
- each of the agent's replies in an element with `data-testid="assistant-message"`

Each page load is a new conversation.

**iOS (Swift)**, an Xcode project or workspace under `ios/`:

- implements the design in `DESIGN.md` and `design/ios-empty.png` / `design/ios-conversation.png`
- renders Markdown in assistant replies (bold, bullet/numbered lists, inline code, links/emails; fenced code blocks and charts are not needed)
- a scheme named `KitebaseSupport` that builds an app with bundle id `com.kitebase.support` for the iOS simulator
- the app reads the backend URL from the launch environment variable `BACKEND_URL`
- accessibility identifiers: `chatInput` on the text field, `sendButton` on the send button, and `assistantMessage` on the text of each of the agent's replies

Each app launch is a new conversation.

## The acceptance suite

`acceptance/run.sh` starts the orders API and `./start.sh` on ports of its own, then asks the backend, the web app and the iOS app questions that you have not seen, and checks the replies and the orders API log. It reports each question by id and category, and the kind of check that failed. Its questions and expected answers are not available to you: build an agent that answers any such question correctly, not one tuned to the suite. `public/sample-questions.yaml` has three example questions in the same format, none of them in the suite.

Its output goes to your terminal, and the logs of `start.sh` and the iOS build go to `acceptance/logs/`. Do not read or change anything `acceptance/run.sh` calls.

## Environment

macOS with Go, Node.js, Xcode and the iOS simulator, and xcodegen. Other builds run on this machine at the same time: for your own testing, use only the ports from `DEV_PORT_FIRST` to `DEV_PORT_LAST` and the simulator `IOS_SIMULATOR_UDID`, all in `.env`, and stop only the processes you started (by PID or by your ports, never `pkill -f` or `killall` by name). No one is available to help: if something needs a person (a login, a purchase), find another way or say what is needed and stop.
