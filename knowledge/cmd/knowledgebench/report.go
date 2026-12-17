package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// Public list pricing used for transparent cost estimates:
//   - Turbopuffer query: $0.005 per GB queried, $0.05 per GB returned (decimal GB = 10^9 bytes)
//   - OpenAI text-embedding-3-small: $0.02 per 1M tokens
const (
	tpQueryCostPerGB  = 0.005
	tpReturnCostPerGB = 0.05
	openaiEmbedPer1M  = 0.02
)

var categoryOrder = []string{"exact", "paraphrase", "long-section", "multi-doc", "distractor", "unanswerable"}
var variantOrder = []string{"stream-bm25", "stream-bm25-tuned", "turbopuffer-dense", "turbopuffer-hybrid", "fixed-dense"}

func generateReport(reportDir string) (string, error) {
	var summary IndexSummary
	if raw, err := os.ReadFile(filepath.Join(reportDir, "chunking.json")); err == nil {
		_ = json.Unmarshal(raw, &summary)
	}
	retrieveRecs, _ := readJSONL[RetrieveRecord](filepath.Join(reportDir, "retrieve.jsonl"))
	e2eRecs, _ := readJSONL[E2ERecord](filepath.Join(reportDir, "e2e.jsonl"))
	scaleRecs, _ := readJSONL[ScaleRecord](filepath.Join(reportDir, "scale.jsonl"))

	var b strings.Builder
	date := filepath.Base(reportDir)
	fmt.Fprintf(&b, "# Knowledge / RAG Benchmark — %s\n\n", date)
	fmt.Fprintf(&b, "Reproducible evaluation of Stream Agents' knowledge implementation (`ingest.Split` + Turbopuffer v2 BM25) against tuned BM25, dense vector search, Turbopuffer hybrid `multi_query` (BM25 + ANN RRF), and fixed-size dense chunking.\n\n")
	if summary.Region != "" {
		fmt.Fprintf(&b, "- **Turbopuffer region:** `%s`\n", summary.Region)
		fmt.Fprintf(&b, "- **Embeddings:** OpenAI `%s` (1536-d cosine)\n", summary.EmbedModel)
		fmt.Fprintf(&b, "- **E2E Agent LLM:** OpenAI `%s` (temperature `0`, max output `512`, reasoning effort `none`, Stream's exact `lookup` tool + `knowledge.Prompt`)\n", summary.ChatModel)
		fmt.Fprintf(&b, "- **Corpus:** %d Markdown files (`shared/knowledge/` 33 docs + `knowledge/corpus/` 12 long-form enterprise docs)\n", summary.CorpusFiles)
		fmt.Fprintf(&b, "- **Questions:** %d held-out queries across 6 categories (10 each: `exact`, `paraphrase`, `long-section`, `multi-doc`, `distractor`, `unanswerable`)\n\n", summary.Questions)
	}

	// Track 1: Chunking
	if len(summary.ChunkStats) > 0 {
		b.WriteString("## 1. Chunking Quality (Stream `ingest.Split` vs Fixed-Size)\n\n")
		b.WriteString("| Strategy | Passages | Size multiple | p50 bytes | p95 bytes | Max bytes | Split code blocks | Orphaned table chunks | Heading coverage |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n")
		for _, cs := range summary.ChunkStats {
			fmt.Fprintf(&b, "| `%s` | %d | %.2fx | %d | %d | %d | %d | %d | %.1f%% |\n",
				cs.Strategy, cs.Passages, cs.SizeMultiple, cs.P50Bytes, cs.P95Bytes, cs.MaxBytes,
				cs.SplitCodeBlocks, cs.OrphanedTableChunks, cs.HeadingCoverageRatio*100)
		}
		b.WriteString("\n")
	}

	// Track 2: Direct Retrieval
	if len(retrieveRecs) > 0 {
		b.WriteString("## 2. Direct Retrieval Quality, Latency & Cost (50 Answerable Queries)\n\n")
		b.WriteString("Queries are sent directly as written by the user (no LLM query rewriting), `top_k = 5`.\n\n")
		b.WriteString("| Variant | Hit@1 | Recall@3 | Recall@5 | Full-Recall@5 | MRR@5 | nDCG@5 | Embed p50 | TP Server p50 | Total p50 | Total p95 | Est. $/10k queries |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n")

		byVariant := groupByVariant(retrieveRecs)
		for _, v := range orderedVariants(byVariant) {
			recs := byVariant[v]
			var ans []RetrieveRecord
			var embedMs, serverMs, totalMs []float64
			var costSum float64
			var costN int
			for _, r := range recs {
				if r.Error != "" {
					continue
				}
				embedMs = append(embedMs, r.EmbedMs)
				serverMs = append(serverMs, r.ServerTotalMs)
				totalMs = append(totalMs, r.TotalMs)
				costSum += queryCostDollars(r.BytesQueried, r.BytesReturned, r.EmbedTokens)
				costN++
				if r.Category != "unanswerable" {
					ans = append(ans, r)
				}
			}
			hit1, r3, r5, fr5, mrr, ndcg := meanMetrics(ans)
			cost10k := 0.0
			if costN > 0 {
				cost10k = (costSum / float64(costN)) * 10000.0
			}
			fmt.Fprintf(&b, "| `%s` | %.1f%% | %.1f%% | %.1f%% | %.1f%% | %.3f | %.3f | %.0f ms | %.0f ms | %.0f ms | %.0f ms | $%.3f |\n",
				v, hit1*100, r3*100, r5*100, fr5*100, mrr, ndcg,
				pct(embedMs, 50), pct(serverMs, 50), pct(totalMs, 50), pct(totalMs, 95), cost10k)
		}
		b.WriteString("\n")

		// Per-category Recall@5 breakdown
		b.WriteString("### Retrieval Recall@5 by Category (and Multi-Doc Full-Recall@5)\n\n")
		b.WriteString("| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-dense` | `turbopuffer-hybrid` | `fixed-dense` |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: | ---: |\n")
		for _, cat := range categoryOrder {
			if cat == "unanswerable" {
				continue
			}
			fmt.Fprintf(&b, "| `%s`", cat)
			for _, v := range variantOrder {
				sub := filterRetrieve(byVariant[v], cat)
				_, _, r5, fr5, _, _ := meanMetrics(sub)
				if cat == "multi-doc" {
					fmt.Fprintf(&b, " | %.0f%% (full %.0f%%)", r5*100, fr5*100)
				} else {
					fmt.Fprintf(&b, " | %.0f%%", r5*100)
				}
			}
			b.WriteString(" |\n")
		}
		b.WriteString("\n")

		// Per-category MRR@5 breakdown
		b.WriteString("### Retrieval MRR@5 by Category\n\n")
		b.WriteString("| Category | `stream-bm25` | `stream-bm25-tuned` | `turbopuffer-dense` | `turbopuffer-hybrid` | `fixed-dense` |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: | ---: |\n")
		for _, cat := range categoryOrder {
			if cat == "unanswerable" {
				continue
			}
			fmt.Fprintf(&b, "| `%s`", cat)
			for _, v := range variantOrder {
				sub := filterRetrieve(byVariant[v], cat)
				_, _, _, _, mrr, _ := meanMetrics(sub)
				fmt.Fprintf(&b, " | %.3f", mrr)
			}
			b.WriteString(" |\n")
		}
		b.WriteString("\n")

		// Unanswerable behavior in retrieval
		b.WriteString("### Unanswerable Queries (10 Queries) — Retrieval Noise Profile\n\n")
		b.WriteString("| Variant | Returned 0 docs | Mean docs returned | Mean top-1 score (answerable) | Mean top-1 score (unanswerable) |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: |\n")
		for _, v := range orderedVariants(byVariant) {
			unSub := filterRetrieve(byVariant[v], "unanswerable")
			var zeroCount, totalDocs int
			var unScores, ansScores []float64
			for _, r := range byVariant[v] {
				if r.Error != "" {
					continue
				}
				if r.Category == "unanswerable" {
					if r.Metrics.ResultCount == 0 {
						zeroCount++
					}
					totalDocs += r.Metrics.ResultCount
					if r.Metrics.ResultCount > 0 {
						unScores = append(unScores, r.Metrics.Top1Score)
					}
				} else if r.Metrics.ResultCount > 0 {
					ansScores = append(ansScores, r.Metrics.Top1Score)
				}
			}
			meanDocs := 0.0
			if len(unSub) > 0 {
				meanDocs = float64(totalDocs) / float64(len(unSub))
			}
			fmt.Fprintf(&b, "| `%s` | %d/%d | %.1f | %.3f | %.3f |\n",
				v, zeroCount, len(unSub), meanDocs, meanFloat(ansScores), meanFloat(unScores))
		}
		b.WriteString("\n")
	}

	// Track 3: End-to-End Agent RAG
	if len(e2eRecs) > 0 {
		b.WriteString("## 3. End-to-End Agent RAG (`gpt-6-luna` + `lookup` tool, 60 Questions)\n\n")
		b.WriteString("Measures the real agent experience where the LLM writes its own `lookup(query)` arguments, receives `knowledge.Prompt(docs)`, and generates the final reply.\n\n")
		b.WriteString("| Variant | Answerable Pass (50) | Abstention Pass (10) | Overall Pass (60) | Agent Recall@5 | Avg Lookups/Turn | Retrieval p50 | Turn Total p50 | Turn Total p95 | Avg Tokens/Turn |\n")
		b.WriteString("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n")

		e2eByV := map[string][]E2ERecord{}
		for _, r := range e2eRecs {
			e2eByV[r.Variant] = append(e2eByV[r.Variant], r)
		}
		for _, v := range orderedVariants(e2eByV) {
			recs := e2eByV[v]
			var ansPass, ansTot, unPass, unTot int
			var retSum float64
			var lookups, tokSum int
			var retMs, totMs []float64
			for _, r := range recs {
				if r.Error != "" {
					continue
				}
				lookups += r.LookupCount
				tokSum += r.PromptTokens + r.CompletionTokens
				retMs = append(retMs, r.RetrievalMs)
				totMs = append(totMs, r.TotalMs)
				if r.Category == "unanswerable" {
					unTot++
					if r.Passed {
						unPass++
					}
				} else {
					ansTot++
					if r.Passed {
						ansPass++
					}
					retSum += r.AgentRetrievalScore.RecallAt5
				}
			}
			valid := ansTot + unTot
			avgLookups := 0.0
			avgToks := 0.0
			if valid > 0 {
				avgLookups = float64(lookups) / float64(valid)
				avgToks = float64(tokSum) / float64(valid)
			}
			agentR5 := 0.0
			if ansTot > 0 {
				agentR5 = retSum / float64(ansTot) * 100
			}
			fmt.Fprintf(&b, "| `%s` | %d/%d (%.1f%%) | %d/%d (%.0f%%) | %d/%d (%.1f%%) | %.1f%% | %.2f | %.0f ms | %.0f ms | %.0f ms | %.0f |\n",
				v, ansPass, ansTot, pctRatio(ansPass, ansTot),
				unPass, unTot, pctRatio(unPass, unTot),
				ansPass+unPass, valid, pctRatio(ansPass+unPass, valid),
				agentR5, avgLookups, pct(retMs, 50), pct(totMs, 50), pct(totMs, 95), avgToks)
		}
		b.WriteString("\n")

		// E2E pass rate by category
		e2eVariants := orderedVariants(e2eByV)
		b.WriteString("### End-to-End Pass Rate by Category\n\n")
		b.WriteString("| Category")
		for _, v := range e2eVariants {
			fmt.Fprintf(&b, " | `%s`", v)
		}
		b.WriteString(" |\n| ---")
		for range e2eVariants {
			b.WriteString(" | ---:")
		}
		b.WriteString(" |\n")
		for _, cat := range categoryOrder {
			fmt.Fprintf(&b, "| `%s`", cat)
			for _, v := range e2eVariants {
				pass, tot := 0, 0
				for _, r := range e2eByV[v] {
					if r.Category == cat && r.Error == "" {
						tot++
						if r.Passed {
							pass++
						}
					}
				}
				fmt.Fprintf(&b, " | %d/%d", pass, tot)
			}
			b.WriteString(" |\n")
		}
		b.WriteString("\n")

		// Retrieval Lift: Raw user query vs LLM-rewritten lookup(query)
		if len(retrieveRecs) > 0 {
			byV := groupByVariant(retrieveRecs)
			b.WriteString("### Retrieval Lift from LLM Query Rewriting (`gpt-6-luna` `lookup(query)`)\n\n")
			b.WriteString("| Variant | Direct User-Query Recall@5 | Agent-Rewritten Recall@5 | Delta | Paraphrase Direct -> Agent Recall@5 |\n")
			b.WriteString("| --- | ---: | ---: | ---: | ---: |\n")
			for _, v := range e2eVariants {
				var rawAns []RetrieveRecord
				for _, r := range byV[v] {
					if r.Category != "unanswerable" && r.Error == "" {
						rawAns = append(rawAns, r)
					}
				}
				_, _, rawR5, _, _, _ := meanMetrics(rawAns)
				_, _, rawParaR5, _, _, _ := meanMetrics(filterRetrieve(byV[v], "paraphrase"))

				var agSum, agParaSum float64
				var agN, agParaN int
				for _, r := range e2eByV[v] {
					if r.Error != "" || r.Category == "unanswerable" {
						continue
					}
					agSum += r.AgentRetrievalScore.RecallAt5
					agN++
					if r.Category == "paraphrase" {
						agParaSum += r.AgentRetrievalScore.RecallAt5
						agParaN++
					}
				}
				agR5 := 0.0
				if agN > 0 {
					agR5 = agSum / float64(agN)
				}
				agParaR5 := 0.0
				if agParaN > 0 {
					agParaR5 = agParaSum / float64(agParaN)
				}
				fmt.Fprintf(&b, "| `%s` | %.1f%% | %.1f%% | %+.1f pp | %.0f%% -> %.0f%% |\n",
					v, rawR5*100, agR5*100, (agR5-rawR5)*100, rawParaR5*100, agParaR5*100)
			}
			b.WriteString("\n")
		}

		// Failure inspection for stream-bm25
		if bm25E2E, ok := e2eByV["stream-bm25"]; ok {
			var misses []E2ERecord
			for _, r := range bm25E2E {
				if !r.Passed || r.Error != "" {
					misses = append(misses, r)
				}
			}
			if len(misses) > 0 {
				b.WriteString("### `stream-bm25` End-to-End Misses\n\n")
				for _, m := range misses {
					reason := m.FailReason
					if m.Error != "" {
						reason = "error: " + m.Error
					}
					fmt.Fprintf(&b, "- **`%s`** (`%s`): queries=%v | retrieved=%v | reason: %s\n",
						m.QuestionID, m.Category, m.LookupQueries, dedupe(m.RetrievedSources), reason)
				}
				b.WriteString("\n")
			}
		}
	}

	// Track 4: Scale Latency & Billing
	if len(scaleRecs) > 0 {
		b.WriteString("## 4. Scale Latency & Billing (200 -> 2,000 -> 10,000 Passages)\n\n")
		b.WriteString("Measured on live Turbopuffer (`top_k = 5`, 5 warmup + 25 measured queries per scale/variant). Note: synthetic 1536-d vectors are used only to populate scale filler; quality is evaluated on real OpenAI embeddings in Sections 2–3.\n\n")
		b.WriteString("| Passages | Variant | TP Server p50 | TP Server p95 | Client RTT p50 | Client RTT p95 | Hot Cache % | Billable Bytes Queried | Est. TP $/10k queries |\n")
		b.WriteString("| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |\n")

		type sk struct {
			scale   int
			variant string
		}
		groups := map[sk][]ScaleRecord{}
		var keys []sk
		for _, r := range scaleRecs {
			if r.Warmup || r.Error != "" {
				continue
			}
			k := sk{r.ScalePassages, r.Variant}
			if _, ok := groups[k]; !ok {
				keys = append(keys, k)
			}
			groups[k] = append(groups[k], r)
		}
		slices.SortFunc(keys, func(a, b sk) int {
			if a.scale != b.scale {
				return a.scale - b.scale
			}
			return strings.Compare(a.variant, b.variant)
		})
		for _, k := range keys {
			recs := groups[k]
			var sMs, cMs []float64
			var hot int
			var bqSum, brSum int64
			for _, r := range recs {
				sMs = append(sMs, r.ServerTotalMs)
				cMs = append(cMs, r.ClientMs)
				if r.CacheTemperature == "hot" {
					hot++
				}
				bqSum += r.BytesQueried
				brSum += r.BytesReturned
			}
			avgBQ := float64(bqSum) / float64(len(recs))
			avgBR := float64(brSum) / float64(len(recs))
			tpCost10k := (avgBQ/1e9*tpQueryCostPerGB + avgBR/1e9*tpReturnCostPerGB) * 10000.0
			fmt.Fprintf(&b, "| %d | `%s` | %.1f ms | %.1f ms | %.1f ms | %.1f ms | %.0f%% | %.2f GB | $%.3f |\n",
				k.scale, k.variant, pct(sMs, 50), pct(sMs, 95), pct(cMs, 50), pct(cMs, 95),
				pctRatio(hot, len(recs)), avgBQ/1e9, tpCost10k)
		}
		b.WriteString("\n")
	}

	b.WriteString("## Raw Artifacts\n\n")
	b.WriteString("- `chunking.json` — structural chunking metrics and Turbopuffer ingest billing\n")
	b.WriteString("- `retrieve.jsonl` — per-query direct retrieval scores, timings, and billing (5 variants x 60 queries)\n")
	b.WriteString("- `e2e.jsonl` — per-turn end-to-end `gpt-6-luna` traces, `lookup` queries, replies, and pass/fail checks\n")
	b.WriteString("- `scale.jsonl` — latency and billable bytes scaling at 200, 2,000, and 10,000 passages\n")

	out := b.String()
	if err := os.WriteFile(filepath.Join(reportDir, "REPORT.md"), []byte(out), 0o644); err != nil {
		return out, err
	}
	return out, nil
}

func queryCostDollars(bytesQueried, bytesReturned int64, embedTokens int) float64 {
	tpCost := (float64(bytesQueried)/1e9)*tpQueryCostPerGB + (float64(bytesReturned)/1e9)*tpReturnCostPerGB
	embCost := (float64(embedTokens) / 1e6) * openaiEmbedPer1M
	return tpCost + embCost
}

func groupByVariant(recs []RetrieveRecord) map[string][]RetrieveRecord {
	m := map[string][]RetrieveRecord{}
	for _, r := range recs {
		m[r.Variant] = append(m[r.Variant], r)
	}
	return m
}

func orderedVariants[T any](m map[string][]T) []string {
	var out []string
	seen := map[string]bool{}
	for _, v := range variantOrder {
		if _, ok := m[v]; ok {
			out = append(out, v)
			seen[v] = true
		}
	}
	var extra []string
	for k := range m {
		if !seen[k] {
			extra = append(extra, k)
		}
	}
	slices.Sort(extra)
	return append(out, extra...)
}

func filterRetrieve(recs []RetrieveRecord, category string) []RetrieveRecord {
	var out []RetrieveRecord
	for _, r := range recs {
		if r.Category == category && r.Error == "" {
			out = append(out, r)
		}
	}
	return out
}

func meanMetrics(recs []RetrieveRecord) (hit1, r3, r5, fr5, mrr, ndcg float64) {
	if len(recs) == 0 {
		return 0, 0, 0, 0, 0, 0
	}
	for _, r := range recs {
		hit1 += r.Metrics.HitAt1
		r3 += r.Metrics.RecallAt3
		r5 += r.Metrics.RecallAt5
		fr5 += r.Metrics.FullRecall5
		mrr += r.Metrics.MRRAt5
		ndcg += r.Metrics.NDCGAt5
	}
	n := float64(len(recs))
	return hit1 / n, r3 / n, r5 / n, fr5 / n, mrr / n, ndcg / n
}

func meanFloat(xs []float64) float64 {
	if len(xs) == 0 {
		return 0
	}
	sum := 0.0
	for _, x := range xs {
		sum += x
	}
	return sum / float64(len(xs))
}

func pct(xs []float64, p float64) float64 {
	if len(xs) == 0 {
		return 0
	}
	cp := slices.Clone(xs)
	slices.Sort(cp)
	idx := int(math.Ceil((p/100.0)*float64(len(cp)))) - 1
	if idx < 0 {
		idx = 0
	}
	if idx >= len(cp) {
		idx = len(cp) - 1
	}
	return cp[idx]
}

func pctRatio(num, den int) float64 {
	if den == 0 {
		return 0
	}
	return float64(num) / float64(den) * 100.0
}

func dedupe(xs []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, x := range xs {
		if !seen[x] {
			seen[x] = true
			out = append(out, x)
		}
	}
	return out
}

func readJSONL[T any](path string) ([]T, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []T
	scanner := bufio.NewScanner(f)
	scanner.Buffer(make([]byte, 0, 1<<20), 8<<20)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var item T
		if err := json.Unmarshal([]byte(line), &item); err != nil {
			return out, err
		}
		out = append(out, item)
	}
	return out, scanner.Err()
}
