package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"
)

const (
	tpDefaultRegion = "gcp-us-east4"
	tpWriteBatch    = 256
)

// TurbopufferClient speaks Turbopuffer's v2 REST API directly for BM25, Dense ANN, and Hybrid multi_query.
type TurbopufferClient struct {
	apiKey  string
	baseURL string
	client  *http.Client
}

func NewTurbopufferClient(apiKey, region string) (*TurbopufferClient, error) {
	if strings.TrimSpace(apiKey) == "" {
		return nil, errors.New("TURBOPUFFER_API_KEY is required")
	}
	if strings.TrimSpace(region) == "" {
		region = tpDefaultRegion
	}
	return &TurbopufferClient{
		apiKey:  apiKey,
		baseURL: "https://" + region + ".turbopuffer.com",
		client:  &http.Client{Timeout: 60 * time.Second},
	}, nil
}

// ScoredDoc is one returned passage with its relevance score/distance.
type ScoredDoc struct {
	ID     string  `json:"id"`
	Text   string  `json:"text"`
	Source string  `json:"source"`
	Score  float64 `json:"score"`
}

// QueryResult includes returned passages plus Turbopuffer billing and performance telemetry.
type QueryResult struct {
	Docs             []ScoredDoc
	ClientMs         float64
	ServerTotalMs    float64
	QueryExecMs      float64
	CacheTemperature string
	CacheHitRatio    float64
	BytesQueried     int64
	BytesReturned    int64
}

type WriteStats struct {
	Requests     int
	BytesWritten int64
	ClientMs     float64
}

// SchemaMode controls how a Turbopuffer namespace is indexed.
type SchemaMode string

const (
	SchemaStreamBM25      SchemaMode = "stream-bm25"       // exact current Stream prod: full_text_search: true on text only
	SchemaStreamBM25Tuned SchemaMode = "stream-bm25-tuned" // stemming + stopwords on text and source
	SchemaDense           SchemaMode = "dense"             // cosine_distance vector only
	SchemaHybrid          SchemaMode = "hybrid"            // full_text_search: true + cosine_distance vector
)

// Upsert writes passages (with optional vectors for dense/hybrid modes) in batches of 256.
func (c *TurbopufferClient) Upsert(ctx context.Context, namespace string, mode SchemaMode, passages []Passage, vectors [][]float32) (WriteStats, error) {
	if (mode == SchemaDense || mode == SchemaHybrid) && len(vectors) != len(passages) {
		return WriteStats{}, fmt.Errorf("vector count %d != passage count %d", len(vectors), len(passages))
	}
	path := "/v2/namespaces/" + url.PathEscape(namespace)
	var stats WriteStats
	startAll := time.Now()

	for start := 0; start < len(passages); start += tpWriteBatch {
		end := min(start+tpWriteBatch, len(passages))
		rows := make([]map[string]any, 0, end-start)
		for i := start; i < end; i++ {
			row := map[string]any{
				"id":     passages[i].ID,
				"text":   passages[i].Text,
				"source": passages[i].Source,
			}
			if mode == SchemaDense || mode == SchemaHybrid {
				row["vector"] = vectors[i]
			}
			rows = append(rows, row)
		}

		body := map[string]any{
			"upsert_rows": rows,
			"schema":      schemaFor(mode),
		}
		if mode == SchemaDense || mode == SchemaHybrid {
			body["distance_metric"] = "cosine_distance"
		}

		var resp struct {
			Billing struct {
				BytesWritten int64 `json:"billable_logical_bytes_written"`
			} `json:"billing"`
		}
		if err := c.call(ctx, http.MethodPost, path, body, &resp); err != nil {
			return stats, err
		}
		stats.Requests++
		stats.BytesWritten += resp.Billing.BytesWritten
	}
	stats.ClientMs = float64(time.Since(startAll).Microseconds()) / 1000.0
	return stats, nil
}

func schemaFor(mode SchemaMode) map[string]any {
	switch mode {
	case SchemaStreamBM25:
		return map[string]any{
			"text":   map[string]any{"type": "string", "full_text_search": true},
			"source": map[string]any{"type": "string"},
		}
	case SchemaStreamBM25Tuned:
		fts := map[string]any{
			"language":         "english",
			"stemming":         true,
			"remove_stopwords": true,
			"tokenizer":        "word_v3",
		}
		return map[string]any{
			"text":   map[string]any{"type": "string", "full_text_search": fts},
			"source": map[string]any{"type": "string", "full_text_search": fts},
		}
	case SchemaDense:
		return map[string]any{
			"text":   map[string]any{"type": "string"},
			"source": map[string]any{"type": "string"},
		}
	case SchemaHybrid:
		return map[string]any{
			"text":   map[string]any{"type": "string", "full_text_search": true},
			"source": map[string]any{"type": "string"},
		}
	default:
		return nil
	}
}

// QueryBM25 executes Stream's exact production BM25 query.
func (c *TurbopufferClient) QueryBM25(ctx context.Context, namespace, query string, topK int) (QueryResult, error) {
	body := map[string]any{
		"rank_by":            []any{"text", "BM25", query},
		"top_k":              topK,
		"include_attributes": []string{"text", "source"},
	}
	return c.querySingle(ctx, namespace, body)
}

// QueryBM25Tuned executes a multi-field BM25 query boosting heading/source matches 2x.
func (c *TurbopufferClient) QueryBM25Tuned(ctx context.Context, namespace, query string, topK int) (QueryResult, error) {
	body := map[string]any{
		"rank_by": []any{
			"Sum",
			[]any{
				[]any{"text", "BM25", query},
				[]any{"Product", []any{2, []any{"source", "BM25", query}}},
			},
		},
		"top_k":              topK,
		"include_attributes": []string{"text", "source"},
	}
	return c.querySingle(ctx, namespace, body)
}

// QueryDense executes an ANN cosine vector query.
func (c *TurbopufferClient) QueryDense(ctx context.Context, namespace string, vec []float32, topK int) (QueryResult, error) {
	body := map[string]any{
		"rank_by":            []any{"vector", "ANN", vec},
		"top_k":              topK,
		"include_attributes": []string{"text", "source"},
	}
	return c.querySingle(ctx, namespace, body)
}

// QueryHybrid executes BM25 + ANN in a single Turbopuffer v2 multi_query request
// and fuses both ranked lists with Reciprocal Rank Fusion (k=60).
func (c *TurbopufferClient) QueryHybrid(ctx context.Context, namespace, query string, vec []float32, topK int) (QueryResult, error) {
	candidateK := max(topK*4, 20)
	body := map[string]any{
		"queries": []map[string]any{
			{
				"rank_by":            []any{"text", "BM25", query},
				"top_k":              candidateK,
				"include_attributes": []string{"text", "source"},
			},
			{
				"rank_by":            []any{"vector", "ANN", vec},
				"top_k":              candidateK,
				"include_attributes": []string{"text", "source"},
			},
		},
	}

	path := "/v2/namespaces/" + url.PathEscape(namespace) + "/query"
	var resp tpMultiQueryResponse
	start := time.Now()
	if err := c.call(ctx, http.MethodPost, path, body, &resp); err != nil {
		return QueryResult{}, err
	}
	elapsedMs := float64(time.Since(start).Microseconds()) / 1000.0

	var lists [][]ScoredDoc
	for _, r := range resp.Results {
		lists = append(lists, decodeRows(r.Rows))
	}
	fused := FuseRRF(lists, 60.0, topK)

	return QueryResult{
		Docs:             fused,
		ClientMs:         elapsedMs,
		ServerTotalMs:    resp.Performance.ServerTotalMs,
		QueryExecMs:      resp.Performance.QueryExecutionMs,
		CacheTemperature: resp.Performance.CacheTemperature,
		CacheHitRatio:    resp.Performance.CacheHitRatio,
		BytesQueried:     resp.Billing.BytesQueried,
		BytesReturned:    resp.Billing.BytesReturned,
	}, nil
}

// FuseRRF combines ranked lists using Reciprocal Rank Fusion: score(d) = sum(1 / (k + rank_i)).
func FuseRRF(lists [][]ScoredDoc, k float64, topK int) []ScoredDoc {
	byID := map[string]ScoredDoc{}
	scores := map[string]float64{}
	for _, list := range lists {
		for rank, doc := range list {
			if _, ok := byID[doc.ID]; !ok {
				byID[doc.ID] = doc
			}
			scores[doc.ID] += 1.0 / (k + float64(rank+1))
		}
	}
	out := make([]ScoredDoc, 0, len(byID))
	for id, doc := range byID {
		doc.Score = scores[id]
		out = append(out, doc)
	}
	slices.SortFunc(out, func(a, b ScoredDoc) int {
		if a.Score > b.Score {
			return -1
		}
		if a.Score < b.Score {
			return 1
		}
		return strings.Compare(a.ID, b.ID)
	})
	if len(out) > topK {
		out = out[:topK]
	}
	return out
}

// Drop deletes a namespace completely so benchmarks leave no storage behind.
func (c *TurbopufferClient) Drop(ctx context.Context, namespace string) error {
	path := "/v2/namespaces/" + url.PathEscape(namespace)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, c.baseURL+path, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+c.apiKey)
	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound || (resp.StatusCode >= 200 && resp.StatusCode < 300) {
		return nil
	}
	detail, _ := io.ReadAll(io.LimitReader(resp.Body, 1024))
	return fmt.Errorf("turbopuffer drop %s: %s: %s", namespace, resp.Status, strings.TrimSpace(string(detail)))
}

func (c *TurbopufferClient) querySingle(ctx context.Context, namespace string, body any) (QueryResult, error) {
	path := "/v2/namespaces/" + url.PathEscape(namespace) + "/query"
	var resp tpQueryResponse
	start := time.Now()
	if err := c.call(ctx, http.MethodPost, path, body, &resp); err != nil {
		return QueryResult{}, err
	}
	elapsedMs := float64(time.Since(start).Microseconds()) / 1000.0
	return QueryResult{
		Docs:             decodeRows(resp.Rows),
		ClientMs:         elapsedMs,
		ServerTotalMs:    resp.Performance.ServerTotalMs,
		QueryExecMs:      resp.Performance.QueryExecutionMs,
		CacheTemperature: resp.Performance.CacheTemperature,
		CacheHitRatio:    resp.Performance.CacheHitRatio,
		BytesQueried:     resp.Billing.BytesQueried,
		BytesReturned:    resp.Billing.BytesReturned,
	}, nil
}

func (c *TurbopufferClient) call(ctx context.Context, method, path string, body, into any) error {
	encoded, err := json.Marshal(body)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, bytes.NewReader(encoded))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+c.apiKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")

	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		detail, _ := io.ReadAll(io.LimitReader(resp.Body, 2048))
		return fmt.Errorf("turbopuffer %s %s: %s: %s", method, path, resp.Status, strings.TrimSpace(string(detail)))
	}
	return json.NewDecoder(resp.Body).Decode(into)
}

func decodeRows(rows []map[string]json.RawMessage) []ScoredDoc {
	docs := make([]ScoredDoc, 0, len(rows))
	for _, row := range rows {
		docs = append(docs, ScoredDoc{
			ID:     readAttr(row, "id"),
			Text:   readAttr(row, "text"),
			Source: readAttr(row, "source"),
			Score:  readScore(row),
		})
	}
	return docs
}

func readAttr(row map[string]json.RawMessage, name string) string {
	raw, ok := row[name]
	if !ok {
		return ""
	}
	var s string
	if err := json.Unmarshal(raw, &s); err == nil {
		return s
	}
	return strings.Trim(string(raw), `"`)
}

func readScore(row map[string]json.RawMessage) float64 {
	raw, ok := row["$dist"]
	if !ok {
		return 0
	}
	var v float64
	if err := json.Unmarshal(raw, &v); err != nil {
		return 0
	}
	return v
}

type tpPerformance struct {
	CacheHitRatio    float64 `json:"cache_hit_ratio"`
	CacheTemperature string  `json:"cache_temperature"`
	ServerTotalMs    float64 `json:"server_total_ms"`
	QueryExecutionMs float64 `json:"query_execution_ms"`
}

type tpQueryBilling struct {
	BytesQueried  int64 `json:"billable_logical_bytes_queried"`
	BytesReturned int64 `json:"billable_logical_bytes_returned"`
}

type tpQueryResponse struct {
	Rows        []map[string]json.RawMessage `json:"rows"`
	Billing     tpQueryBilling               `json:"billing"`
	Performance tpPerformance                `json:"performance"`
}

type tpMultiQueryResponse struct {
	Results []struct {
		Rows []map[string]json.RawMessage `json:"rows"`
	} `json:"results"`
	Billing     tpQueryBilling `json:"billing"`
	Performance tpPerformance  `json:"performance"`
}
