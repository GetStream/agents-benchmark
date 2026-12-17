# Knowledge / RAG Benchmark — 2026-12-17

Reproducible evaluation of Stream Agents' knowledge implementation (`ingest.Split` + Turbopuffer v2 BM25) against tuned BM25, dense vector search, Turbopuffer hybrid `multi_query` (BM25 + ANN RRF), and fixed-size dense chunking.

- **Turbopuffer region:** `gcp-us-east4`
- **Embeddings:** OpenAI `text-embedding-3-small` (1536-d cosine)
- **E2E Agent LLM:** OpenAI `gpt-6-luna` (temperature `0`, max output `512`, reasoning effort `none`, Stream's exact `lookup` tool + `knowledge.Prompt`)
- **Corpus:** 45 Markdown files (`shared/knowledge/` 33 docs + `knowledge/corpus/` 12 long-form enterprise docs)
- **Questions:** 60 held-out queries across 6 categories (10 each: `exact`, `paraphrase`, `long-section`, `multi-doc`, `distractor`, `unanswerable`)

## 1. Chunking Quality (Stream `ingest.Split` vs Fixed-Size)

| Strategy | Passages | Size multiple | p50 bytes | p95 bytes | Max bytes | Split code blocks | Orphaned table chunks | Heading coverage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `stream-ingest` | 122 | 1.15x | 604 | 1126 | 1229 | 0 | 0 | 100.0% |
| `fixed-1000-200` | 107 | 1.24x | 991 | 1000 | 1003 | 3 | 14 | 86.9% |

## 2. Direct Retrieval Quality, Latency & Cost (50 Answerable Queries)

Queries are sent directly as written by the user (no LLM query rewriting), `top_k = 5`.

| Variant | Hit@1 | Recall@3 | Recall@5 | Full-Recall@5 | MRR@5 | nDCG@5 | Embed p50 | TP Server p50 | Total p50 | Total p95 | Est. $/10k queries |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `stream-bm25` | 90.0% | 95.0% | 98.0% | 96.0% | 0.945 | 0.944 | 0 ms | 13 ms | 84 ms | 114 ms | $64.002 |
| `stream-bm25-tuned` | 86.0% | 89.0% | 96.0% | 94.0% | 0.903 | 0.899 | 0 ms | 12 ms | 84 ms | 101 ms | $64.002 |
| `turbopuffer-dense` | 92.0% | 95.0% | 97.0% | 94.0% | 0.957 | 0.945 | 237 ms | 13 ms | 330 ms | 375 ms | $64.006 |
| `turbopuffer-hybrid` | 92.0% | 97.0% | 99.0% | 98.0% | 0.960 | 0.960 | 254 ms | 13 ms | 343 ms | 450 ms | $128.020 |
| `fixed-dense` | 92.0% | 95.0% | 98.0% | 96.0% | 0.957 | 0.947 | 242 ms | 13 ms | 331 ms | 429 ms | $64.007 |

### Retrieval Recall@5 by Category (and Multi-Doc Full-Recall@5)

| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-dense` | `turbopuffer-hybrid` | `fixed-dense` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `exact` | 100% | 90% | 100% | 100% | 100% |
| `paraphrase` | 100% | 100% | 100% | 100% | 100% |
| `long-section` | 100% | 100% | 100% | 100% | 100% |
| `multi-doc` | 90% (full 80%) | 90% (full 80%) | 85% (full 70%) | 95% (full 90%) | 90% (full 80%) |
| `distractor` | 100% | 100% | 100% | 100% | 100% |

### Retrieval MRR@5 by Category

| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-dense` | `turbopuffer-hybrid` | `fixed-dense` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `exact` | 0.950 | 0.695 | 0.950 | 0.950 | 0.950 |
| `paraphrase` | 0.950 | 0.870 | 1.000 | 1.000 | 1.000 |
| `long-section` | 0.950 | 0.950 | 1.000 | 0.950 | 1.000 |
| `multi-doc` | 0.875 | 1.000 | 0.900 | 0.900 | 0.933 |
| `distractor` | 1.000 | 1.000 | 0.933 | 1.000 | 0.900 |

### Unanswerable Queries (10 Queries) — Retrieval Noise Profile

| Variant | Returned 0 docs | Mean docs returned | Mean top-1 score (answerable) | Mean top-1 score (unanswerable) |
| --- | ---: | ---: | ---: | ---: |
| `stream-bm25` | 0/10 | 5.0 | 25.430 | 10.297 |
| `stream-bm25-tuned` | 0/10 | 5.0 | 40.083 | 17.713 |
| `turbopuffer-dense` | 0/10 | 5.0 | 0.392 | 0.454 |
| `turbopuffer-hybrid` | 0/10 | 5.0 | 0.033 | 0.032 |
| `fixed-dense` | 0/10 | 5.0 | 0.428 | 0.455 |

## 3. End-to-End Agent RAG (`gpt-6-luna` + `lookup` tool, 60 Questions)

Measures the real agent experience where the LLM writes its own `lookup(query)` arguments, receives `knowledge.Prompt(docs)`, and generates the final reply.

| Variant | Answerable Pass (50) | Abstention Pass (10) | Overall Pass (60) | Agent Recall@5 | Avg Lookups/Turn | Retrieval p50 | Turn Total p50 | Turn Total p95 | Avg Tokens/Turn |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `stream-bm25` | 49/50 (98.0%) | 10/10 (100%) | 59/60 (98.3%) | 99.0% | 1.02 | 82 ms | 3914 ms | 5842 ms | 1663 |
| `stream-bm25-tuned` | 50/50 (100.0%) | 10/10 (100%) | 60/60 (100.0%) | 100.0% | 1.02 | 83 ms | 4065 ms | 6073 ms | 1612 |
| `turbopuffer-hybrid` | 50/50 (100.0%) | 10/10 (100%) | 60/60 (100.0%) | 99.0% | 1.02 | 329 ms | 4275 ms | 6206 ms | 1647 |
| `fixed-dense` | 48/50 (96.0%) | 10/10 (100%) | 58/60 (96.7%) | 97.0% | 1.05 | 329 ms | 4117 ms | 5668 ms | 1920 |

### End-to-End Pass Rate by Category

| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-hybrid` | `fixed-dense` |
| --- | ---: | ---: | ---: | ---: |
| `exact` | 10/10 | 10/10 | 10/10 | 8/10 |
| `paraphrase` | 9/10 | 10/10 | 10/10 | 10/10 |
| `long-section` | 10/10 | 10/10 | 10/10 | 10/10 |
| `multi-doc` | 10/10 | 10/10 | 10/10 | 10/10 |
| `distractor` | 10/10 | 10/10 | 10/10 | 10/10 |
| `unanswerable` | 10/10 | 10/10 | 10/10 | 10/10 |

### Retrieval Lift from LLM Query Rewriting (`gpt-6-luna` `lookup(query)`)

| Variant | Direct User-Query Recall@5 | Agent-Rewritten Recall@5 | Delta | Paraphrase Direct -> Agent Recall@5 |
| --- | ---: | ---: | ---: | ---: |
| `stream-bm25` | 98.0% | 99.0% | +1.0 pp | 100% -> 100% |
| `stream-bm25-tuned` | 96.0% | 100.0% | +4.0 pp | 100% -> 100% |
| `turbopuffer-hybrid` | 99.0% | 99.0% | +0.0 pp | 100% -> 100% |
| `fixed-dense` | 98.0% | 97.0% | -1.0 pp | 100% -> 100% |

### `stream-bm25` End-to-End Misses

- **`pa03`** (`paraphrase`): queries=[Kitebase offline documents MacBook airplane no Wi-Fi keep documents handy edit offline limit number of documents] | retrieved=[enterprise-billing-and-po.md troubleshooting-error-codes.md offline-and-conflict-resolution.md release-notes-2026.md] | reason: missing any of [500 2,000 2000]

## 4. Scale Latency & Billing (200 -> 2,000 -> 10,000 Passages)

Measured on live Turbopuffer (`top_k = 5`, 5 warmup + 25 measured queries per scale/variant). Note: synthetic 1536-d vectors are used only to populate scale filler; quality is evaluated on real OpenAI embeddings in Sections 2–3.

| Passages | Variant | TP Server p50 | TP Server p95 | Client RTT p50 | Client RTT p95 | Hot Cache % | Billable Bytes Queried | Est. TP $/10k queries |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 200 | `stream-bm25` | 13.0 ms | 19.0 ms | 79.2 ms | 92.7 ms | 100% | 1.28 GB | $64.002 |
| 200 | `turbopuffer-dense` | 13.0 ms | 25.0 ms | 82.0 ms | 93.5 ms | 100% | 1.28 GB | $64.002 |
| 200 | `turbopuffer-hybrid` | 12.0 ms | 18.0 ms | 80.9 ms | 103.9 ms | 100% | 2.56 GB | $128.015 |
| 2000 | `stream-bm25` | 14.0 ms | 22.0 ms | 83.5 ms | 96.2 ms | 100% | 1.28 GB | $64.002 |
| 2000 | `turbopuffer-dense` | 15.0 ms | 19.0 ms | 80.8 ms | 93.3 ms | 100% | 1.28 GB | $64.002 |
| 2000 | `turbopuffer-hybrid` | 15.0 ms | 25.0 ms | 81.0 ms | 94.4 ms | 100% | 2.56 GB | $128.016 |
| 10000 | `stream-bm25` | 50.0 ms | 142.0 ms | 116.8 ms | 216.7 ms | 100% | 1.28 GB | $64.002 |
| 10000 | `turbopuffer-dense` | 20.0 ms | 27.0 ms | 86.7 ms | 93.8 ms | 100% | 1.28 GB | $64.002 |
| 10000 | `turbopuffer-hybrid` | 37.0 ms | 70.0 ms | 116.5 ms | 142.3 ms | 100% | 2.56 GB | $128.017 |

## Raw Artifacts

- `chunking.json` — structural chunking metrics and Turbopuffer ingest billing
- `retrieve.jsonl` — per-query direct retrieval scores, timings, and billing (5 variants x 60 queries)
- `e2e.jsonl` — per-turn end-to-end `gpt-6-luna` traces, `lookup` queries, replies, and pass/fail checks
- `scale.jsonl` — latency and billable bytes scaling at 200, 2,000, and 10,000 passages
