package main

import (
	"context"
	"fmt"
	"os"
	"sync"
)

// E2ERecord is one line in e2e.jsonl.
type E2ERecord struct {
	Variant             string           `json:"variant"`
	Model               string           `json:"model"`
	QuestionID          string           `json:"question_id"`
	Category            string           `json:"category"`
	Question            string           `json:"question"`
	ExpectedSources     []string         `json:"expected_sources"`
	LookupQueries       []string         `json:"lookup_queries"`
	LookupCount         int              `json:"lookup_count"`
	RetrievedSources    []string         `json:"retrieved_sources"`
	AgentRetrievalScore RetrievalMetrics `json:"agent_retrieval"`
	Reply               string           `json:"reply"`
	Passed              bool             `json:"passed"`
	FailReason          string           `json:"fail_reason,omitempty"`
	TotalMs             float64          `json:"total_ms"`
	RetrievalMs         float64          `json:"retrieval_ms"`
	PromptTokens        int              `json:"prompt_tokens"`
	CompletionTokens    int              `json:"completion_tokens"`
	BytesQueriedTotal   int64            `json:"bytes_queried_total"`
	Error               string           `json:"error,omitempty"`
}

func runE2E(
	ctx context.Context,
	tp *TurbopufferClient,
	oa *OpenAIClient,
	model string,
	indexed []IndexedVariant,
	questions []Question,
	concurrency int,
	outPath string,
) ([]E2ERecord, error) {
	if concurrency <= 0 {
		concurrency = 4
	}
	type job struct {
		iv IndexedVariant
		q  Question
	}
	jobs := make([]job, 0, len(indexed)*len(questions))
	for _, q := range questions {
		for _, iv := range indexed {
			jobs = append(jobs, job{iv: iv, q: q})
		}
	}

	records := make([]E2ERecord, len(jobs))
	sem := make(chan struct{}, concurrency)
	var wg sync.WaitGroup
	var mu sync.Mutex
	completed := 0

	for idx, j := range jobs {
		wg.Add(1)
		sem <- struct{}{}
		go func(idx int, j job) {
			defer wg.Done()
			defer func() { <-sem }()

			lookupFn := func(ctx context.Context, query string) (QueryResult, float64, error) {
				qr, embedMs, _, err := queryVariant(ctx, tp, oa, j.iv, query, 5)
				return qr, embedMs, err
			}

			turn, err := oa.RunAgentTurn(ctx, model, j.q.Question, lookupFn)
			rec := E2ERecord{
				Variant:         j.iv.Spec.Name,
				Model:           model,
				QuestionID:      j.q.ID,
				Category:        j.q.Category,
				Question:        j.q.Question,
				ExpectedSources: j.q.ExpectedSources,
			}
			if err != nil {
				rec.Error = err.Error()
			} else {
				rec.LookupQueries = turn.LookupQueries
				rec.LookupCount = turn.LookupCount
				rec.Reply = turn.Reply
				rec.TotalMs = turn.TotalMs
				rec.RetrievalMs = turn.RetrievalMs
				rec.PromptTokens = turn.PromptTokens
				rec.CompletionTokens = turn.CompletionTokens
				rec.BytesQueriedTotal = turn.BytesQueriedTotal
				rec.AgentRetrievalScore = ScoreRetrieval(j.q.ExpectedSources, turn.RetrievedDocs)
				for _, d := range turn.RetrievedDocs {
					rec.RetrievedSources = append(rec.RetrievedSources, SourceFile(d.Source))
				}
				rec.Passed, rec.FailReason = CheckAnswer(turn.Reply, j.q.Expect)
			}
			records[idx] = rec

			mu.Lock()
			completed++
			if completed%20 == 0 || completed == len(jobs) {
				fmt.Fprintf(os.Stderr, "e2e: %d/%d agent turns completed\n", completed, len(jobs))
			}
			mu.Unlock()
		}(idx, j)
	}
	wg.Wait()

	if err := writeJSONL(outPath, records); err != nil {
		return nil, err
	}
	return records, nil
}
