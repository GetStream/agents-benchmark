# Knowledge / RAG Benchmark

Measures how well Stream Agents' knowledge implementation (`ingest.Split` + Turbopuffer v2 BM25) performs on realistic enterprise documentation across retrieval quality, end-to-end agent answer accuracy, abstention on unanswerable questions, latency, and cost.

## What it tests

Stream Agents currently indexes Markdown passages using a heading-, code-, and table-header-preserving chunker (`acceleration/internal/knowledge/ingest`) and queries Turbopuffer v2 with **BM25 only** (`rank_by: ["text", "BM25", query]`, `full_text_search: true` on `text`, `top_k = 5`) — no embedding round trip and no vector index.

This suite benchmarks that exact production setup against four alternatives on the same corpus, same held-out questions, same Turbopuffer region (`gcp-us-east4`), and same LLM (`openai/gpt-6-luna`):

| Variant | Chunking | Turbopuffer Schema | Query Method | Embedding Call |
| --- | --- | --- | --- | --- |
| `stream-bm25` *(current prod)* | Stream `ingest.Split` (1200) | `full_text_search: true` on `text` | `BM25(text)`, top-5 | None |
| `stream-bm25-tuned` | Stream `ingest.Split` (1200) | English `stemming: true`, `remove_stopwords: true`, `word_v3` on `text` + `source` | `Sum(BM25(text), 2 * BM25(source))`, top-5 | None |
| `turbopuffer-dense` | Stream `ingest.Split` (1200) | `text-embedding-3-small` (1536-d cosine) | `ANN(vector)`, top-5 | OpenAI per query |
| `turbopuffer-hybrid` | Stream `ingest.Split` (1200) | `full_text_search: true` + `text-embedding-3-small` (1536-d cosine) | Turbopuffer v2 `multi_query` (`BM25` + `ANN`) fused via RRF (`k=60`), top-5 | OpenAI per query |
| `fixed-dense` *(LangChain / eve style)* | Fixed 1000-char, 200-char overlap | `text-embedding-3-small` (1536-d cosine) | `ANN(vector)`, top-5 | OpenAI per query |

## Corpus and held-out questions

- **Corpus (45 Markdown files):** the 33 Kitebase docs in [`../shared/knowledge/`](../shared/knowledge/) plus 12 long-form enterprise documents in [`corpus/`](corpus/) (REST API v3 reference, 46-row audit log catalog, enterprise PO/consolidated billing, security/BYOK whitepaper, Scribe hardware manual, Confluence/Notion migration guide, offline/conflict resolution, 2026 release notes, SCIM runbook, space permissions, webhooks guide, and regional compliance).
- **Questions (60 held-out queries in [`questions.yaml`](questions.yaml)):** 10 per category:
  - `exact` — error codes (`ERR_SCIM_412`, `SCR-302`, `KB-507`), SKUs (`KS-200`), HTTP headers, firmware versions.
  - `paraphrase` — natural caller phrasing using synonyms with low lexical overlap against the target doc.
  - `long-section` — facts buried deep inside multi-chunk sections and rows 25–46 of split Markdown tables.
  - `multi-doc` — questions requiring 2 distinct documents in top-5 to answer completely.
  - `distractor` — high keyword overlap across plans, regions, hardware generations, or API versions.
  - `unanswerable` — plausible Kitebase questions absent from the entire corpus (tests retrieval noise and E2E abstention).

## Four tracks

1. **Chunking quality (`knowledgebench chunk`):** deterministic comparison of Stream `ingest.Split` vs fixed-size 1000/200 chunking (split code blocks, orphaned table chunks without headers, heading coverage, storage multiple).
2. **Direct retrieval (`retrieve.jsonl`):** all 5 variants × 60 raw user queries on live Turbopuffer, measuring Hit@1, Recall@3, Recall@5, Full-Recall@5, MRR@5, nDCG@5, latency (`embed_ms`, `tp_server_ms`, total p50/p95), and estimated $/10k queries.
3. **End-to-end Agent RAG (`e2e.jsonl`):** `gpt-6-luna` (temperature `0`, max tokens `512`, reasoning effort `none`) calling Stream's exact `lookup(query)` tool and receiving `knowledge.Prompt(docs)` across 60 questions — measuring answer accuracy, abstention accuracy, LLM query-rewriting retrieval lift, lookup retries, and turn latency.
4. **Scale latency & billing (`scale.jsonl`):** Turbopuffer `stream-bm25`, `turbopuffer-dense`, and `turbopuffer-hybrid` latency and billable bytes across 200, 2,000, and 10,000 passages.

All scratch Turbopuffer namespaces (`kb-bench-*`) are deleted automatically on exit.

## Running it

```bash
export TURBOPUFFER_API_KEY=...
export OPENAI_API_KEY=...

./run.sh                       # full suite -> reports/<YYYY-MM-DD>/REPORT.md
go run ./cmd/knowledgebench chunk              # local chunking analysis only (no API keys)
go run ./cmd/knowledgebench report -dir reports/2026-12-09
go test ./...
```

Latest report: [reports/2026-12-21/REPORT.md](reports/2026-12-21/REPORT.md) (earlier: [2026-12-17](reports/2026-12-17/REPORT.md), [2026-12-09](reports/2026-12-09/REPORT.md)).
