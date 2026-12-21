# Knowledge / RAG Benchmark — 2026-12-21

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
| `stream-bm25` | 90.0% | 95.0% | 98.0% | 96.0% | 0.945 | 0.944 | 0 ms | 13 ms | 73 ms | 94 ms | $64.002 |
| `stream-bm25-tuned` | 86.0% | 89.0% | 96.0% | 94.0% | 0.903 | 0.899 | 0 ms | 13 ms | 72 ms | 83 ms | $64.002 |
| `turbopuffer-dense` | 92.0% | 95.0% | 97.0% | 94.0% | 0.957 | 0.945 | 245 ms | 13 ms | 327 ms | 402 ms | $64.006 |
| `turbopuffer-hybrid` | 92.0% | 97.0% | 99.0% | 98.0% | 0.960 | 0.960 | 253 ms | 13 ms | 338 ms | 477 ms | $128.020 |
| `fixed-dense` | 92.0% | 95.0% | 98.0% | 96.0% | 0.957 | 0.947 | 241 ms | 12 ms | 322 ms | 399 ms | $64.007 |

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
| `stream-bm25` | 49/50 (98.0%) | 10/10 (100%) | 59/60 (98.3%) | 99.0% | 1.00 | 73 ms | 2055 ms | 3226 ms | 1626 |
| `stream-bm25-tuned` | 49/50 (98.0%) | 10/10 (100%) | 59/60 (98.3%) | 100.0% | 1.00 | 71 ms | 2099 ms | 2768 ms | 1572 |
| `turbopuffer-hybrid` | 49/50 (98.0%) | 10/10 (100%) | 59/60 (98.3%) | 98.0% | 1.02 | 325 ms | 2385 ms | 3737 ms | 1644 |
| `fixed-dense` | 47/50 (94.0%) | 9/10 (90%) | 56/60 (93.3%) | 97.0% | 1.05 | 329 ms | 2413 ms | 3340 ms | 1915 |

### End-to-End Pass Rate by Category

| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-hybrid` | `fixed-dense` |
| --- | ---: | ---: | ---: | ---: |
| `exact` | 10/10 | 10/10 | 10/10 | 7/10 |
| `paraphrase` | 10/10 | 10/10 | 10/10 | 10/10 |
| `long-section` | 10/10 | 10/10 | 10/10 | 10/10 |
| `multi-doc` | 9/10 | 9/10 | 9/10 | 10/10 |
| `distractor` | 10/10 | 10/10 | 10/10 | 10/10 |
| `unanswerable` | 10/10 | 10/10 | 10/10 | 9/10 |

### Retrieval Lift from LLM Query Rewriting (`gpt-6-luna` `lookup(query)`)

| Variant | Direct User-Query Recall@5 | Agent-Rewritten Recall@5 | Delta | Paraphrase Direct -> Agent Recall@5 |
| --- | ---: | ---: | ---: | ---: |
| `stream-bm25` | 98.0% | 99.0% | +1.0 pp | 100% -> 100% |
| `stream-bm25-tuned` | 96.0% | 100.0% | +4.0 pp | 100% -> 100% |
| `turbopuffer-hybrid` | 99.0% | 98.0% | -1.0 pp | 100% -> 100% |
| `fixed-dense` | 98.0% | 97.0% | -1.0 pp | 100% -> 100% |

### `stream-bm25` End-to-End Misses

- **`md06`** (`multi-doc`): queries=[replacement nib pack price cost SKU return policy after opening] | retrieved=[scribe-tablet.md hardware-scribe-manual.md returns-and-warranty.md] | reason: missing any of [non-returnable cannot be returned not returnable]

## 4. Scale Latency & Billing (200 -> 2,000 -> 10,000 Passages)

Measured on live Turbopuffer (`top_k = 5`, 5 warmup + 25 measured queries per scale/variant). Note: synthetic 1536-d vectors are used only to populate scale filler; quality is evaluated on real OpenAI embeddings in Sections 2–3.

| Passages | Variant | TP Server p50 | TP Server p95 | Client RTT p50 | Client RTT p95 | Hot Cache % | Billable Bytes Queried | Est. TP $/10k queries |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 200 | `stream-bm25` | 13.0 ms | 16.0 ms | 73.8 ms | 90.9 ms | 100% | 1.28 GB | $64.002 |
| 200 | `turbopuffer-dense` | 13.0 ms | 18.0 ms | 81.8 ms | 86.8 ms | 100% | 1.28 GB | $64.002 |
| 200 | `turbopuffer-hybrid` | 14.0 ms | 27.0 ms | 85.5 ms | 102.8 ms | 100% | 2.56 GB | $128.015 |
| 2000 | `stream-bm25` | 13.0 ms | 32.0 ms | 76.9 ms | 100.2 ms | 100% | 1.28 GB | $64.002 |
| 2000 | `turbopuffer-dense` | 15.0 ms | 18.0 ms | 82.1 ms | 87.1 ms | 100% | 1.28 GB | $64.002 |
| 2000 | `turbopuffer-hybrid` | 16.0 ms | 20.0 ms | 89.4 ms | 121.0 ms | 100% | 2.56 GB | $128.016 |
| 10000 | `stream-bm25` | 25.0 ms | 68.0 ms | 99.4 ms | 122.6 ms | 100% | 1.28 GB | $64.002 |
| 10000 | `turbopuffer-dense` | 21.0 ms | 26.0 ms | 86.2 ms | 95.5 ms | 100% | 1.28 GB | $64.002 |
| 10000 | `turbopuffer-hybrid` | 30.0 ms | 69.0 ms | 95.9 ms | 134.4 ms | 100% | 2.56 GB | $128.017 |

## Raw Artifacts

- `chunking.json` — structural chunking metrics and Turbopuffer ingest billing
- `retrieve.jsonl` — per-query direct retrieval scores, timings, and billing (5 variants x 60 queries)
- `e2e.jsonl` — per-turn end-to-end `gpt-6-luna` traces, `lookup` queries, replies, and pass/fail checks
- `scale.jsonl` — latency and billable bytes scaling at 200, 2,000, and 10,000 passages
