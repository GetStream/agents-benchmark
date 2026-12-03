# Chat latency

Time to first token (TTFT) and total time, p50/p95, from California (GCP us-west2) and the EU (GCP europe-west4), against three agents self-hosted on one Nebius VM in eu-north1. All three call the same model on Nebius AI Studio with the same temperature and max tokens, pinned in [config.yaml](config.yaml).

## The agents

Each one is built from `shared/`: the same system prompt ([agents/instructions.md](agents/instructions.md)), knowledge and skills, without the `get_order_status` tool. Each one gets the same shape: the model searches the knowledge base through a tool, loads a skill through a tool, then answers.

| Framework | Server | Knowledge | Skills |
| --- | --- | --- | --- |
| Stream | the router (`acceleration/cmd/router` of Vision-Agents) in Docker, with Postgres and Redis | the agent's knowledge base on the router (turbopuffer BM25) | `skills/` of the agent directory |
| LangChain | `langgraph dev`, the in-memory Agent Server | `InMemoryVectorStore`, 1000-character chunks, top 4 | a `load_skill` tool |
| eve | `eve start` | an in-memory vector index, 1000-character chunks, top 4 | `agent/skills/` |

`agents/prepare.sh` copies `shared/` into each one. `shared/questions.yaml` never goes to the server.

## Measuring

`chatbench` (Go, `cmd/chatbench`) opens a new conversation per request and sends one question from the `knowledge` and `skill` categories. TTFT runs from sending the message to the first non-empty text delta; total, to the end of the turn. Opening the conversation is recorded apart, as `setup`. Each request goes to all three frameworks in a rotating order, so they share any drift in the model's latency. The first 5 of the 50 per framework and region are warmup.

`chatbench rtt` measures the network: TCP connect and an HTTP health check to each port, before and after the run. `chatbench direct` streams the same questions to the model from the VM with no tools: the floor no framework can beat.

## Running it

```bash
infra/nebius-create.sh                      # the server VM, id in infra/state/nebius.env
NEBIUS_API_KEY=... infra/setup-server.sh    # build and start the three agents
infra/gcp-create.sh                         # the two e2-small clients
NEBIUS_API_KEY=... infra/run-bench.sh       # results in reports/<date>/
infra/gcp-delete.sh
infra/nebius-delete.sh
```

`NEBIUS_API_KEY` is a Nebius AI Studio key. `setup-server.sh` reads `TURBOPUFFER_API_KEY` from the Vision-Agents `.env` and builds the router at `VA_COMMIT` (default: that checkout's HEAD).
