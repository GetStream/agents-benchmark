package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// VariantSpec defines one retrieval strategy evaluated in Track 2 and Track 3.
type VariantSpec struct {
	Name       string
	Chunker    string // "stream" or "fixed"
	Schema     SchemaMode
	NeedsEmbed bool
}

var allVariants = []VariantSpec{
	{Name: "stream-bm25", Chunker: "stream", Schema: SchemaStreamBM25, NeedsEmbed: false},
	{Name: "stream-bm25-tuned", Chunker: "stream", Schema: SchemaStreamBM25Tuned, NeedsEmbed: false},
	{Name: "turbopuffer-dense", Chunker: "stream", Schema: SchemaDense, NeedsEmbed: true},
	{Name: "turbopuffer-hybrid", Chunker: "stream", Schema: SchemaHybrid, NeedsEmbed: true},
	{Name: "fixed-dense", Chunker: "fixed", Schema: SchemaDense, NeedsEmbed: true},
}

// RetrieveRecord is one line in retrieve.jsonl.
type RetrieveRecord struct {
	Variant          string           `json:"variant"`
	QuestionID       string           `json:"question_id"`
	Category         string           `json:"category"`
	Query            string           `json:"query"`
	ExpectedSources  []string         `json:"expected_sources"`
	ReturnedSources  []string         `json:"returned_sources"`
	ReturnedIDs      []string         `json:"returned_ids"`
	Metrics          RetrievalMetrics `json:"metrics"`
	EmbedMs          float64          `json:"embed_ms"`
	EmbedTokens      int              `json:"embed_tokens"`
	ClientMs         float64          `json:"client_ms"`
	ServerTotalMs    float64          `json:"server_total_ms"`
	QueryExecMs      float64          `json:"query_exec_ms"`
	TotalMs          float64          `json:"total_ms"`
	CacheTemperature string           `json:"cache_temperature"`
	BytesQueried     int64            `json:"bytes_queried"`
	BytesReturned    int64            `json:"bytes_returned"`
	Error            string           `json:"error,omitempty"`
}

// IndexedVariant holds the live Turbopuffer namespace and ingest stats for one variant.
type IndexedVariant struct {
	Spec           VariantSpec
	Namespace      string
	Passages       int
	WriteBytes     int64
	WriteMs        float64
	IndexEmbedToks int
	IndexEmbedMs   float64
}

// IndexSummary is written to chunking.json alongside chunk stats.
type IndexSummary struct {
	Timestamp   string           `json:"timestamp"`
	Region      string           `json:"region"`
	EmbedModel  string           `json:"embed_model"`
	ChatModel   string           `json:"chat_model"`
	ChunkStats  []ChunkStats     `json:"chunk_stats"`
	IndexStats  []IndexedVariant `json:"index_stats"`
	CorpusFiles int              `json:"corpus_files"`
	Questions   int              `json:"questions"`
}

func buildPassages(files []CorpusFile) (streamPassages, fixedPassages []Passage, stats []ChunkStats) {
	for _, f := range files {
		streamPassages = append(streamPassages, SplitStream(f.Name, f.Content, DefaultChunk, DefaultLimits)...)
		fixedPassages = append(fixedPassages, SplitFixed(f.Name, f.Content, 1000, 200)...)
	}
	stats = []ChunkStats{
		AnalyzeChunks("stream-ingest", files, streamPassages),
		AnalyzeChunks("fixed-1000-200", files, fixedPassages),
	}
	return streamPassages, fixedPassages, stats
}

// indexVariants embeds (once per chunker) and upserts all requested variants into scratch Turbopuffer namespaces.
func indexVariants(
	ctx context.Context,
	tp *TurbopufferClient,
	oa *OpenAIClient,
	runID string,
	variants []VariantSpec,
	streamPassages, fixedPassages []Passage,
) ([]IndexedVariant, error) {
	needStreamEmbed := false
	needFixedEmbed := false
	for _, v := range variants {
		if v.NeedsEmbed && v.Chunker == "stream" {
			needStreamEmbed = true
		}
		if v.NeedsEmbed && v.Chunker == "fixed" {
			needFixedEmbed = true
		}
	}

	var streamVecs, fixedVecs [][]float32
	var streamEmbedToks, fixedEmbedToks int
	var streamEmbedMs, fixedEmbedMs float64

	if needStreamEmbed {
		texts := make([]string, len(streamPassages))
		for i, p := range streamPassages {
			texts[i] = p.Text
		}
		var err error
		streamVecs, streamEmbedToks, streamEmbedMs, err = oa.EmbedBatch(ctx, defaultEmbedModel, texts)
		if err != nil {
			return nil, fmt.Errorf("embed stream passages: %w", err)
		}
		fmt.Fprintf(os.Stderr, "embedded %d stream passages (%d tokens, %.0f ms)\n", len(streamPassages), streamEmbedToks, streamEmbedMs)
	}
	if needFixedEmbed {
		texts := make([]string, len(fixedPassages))
		for i, p := range fixedPassages {
			texts[i] = p.Text
		}
		var err error
		fixedVecs, fixedEmbedToks, fixedEmbedMs, err = oa.EmbedBatch(ctx, defaultEmbedModel, texts)
		if err != nil {
			return nil, fmt.Errorf("embed fixed passages: %w", err)
		}
		fmt.Fprintf(os.Stderr, "embedded %d fixed passages (%d tokens, %.0f ms)\n", len(fixedPassages), fixedEmbedToks, fixedEmbedMs)
	}

	indexed := make([]IndexedVariant, 0, len(variants))
	for _, v := range variants {
		ns := fmt.Sprintf("kb-bench-%s-%s", runID, v.Name)
		passages := streamPassages
		vecs := streamVecs
		embToks, embMs := streamEmbedToks, streamEmbedMs
		if v.Chunker == "fixed" {
			passages = fixedPassages
			vecs = fixedVecs
			embToks, embMs = fixedEmbedToks, fixedEmbedMs
		}
		if !v.NeedsEmbed {
			vecs = nil
			embToks, embMs = 0, 0
		}

		ws, err := tp.Upsert(ctx, ns, v.Schema, passages, vecs)
		if err != nil {
			return indexed, fmt.Errorf("upsert %s: %w", v.Name, err)
		}
		fmt.Fprintf(os.Stderr, "indexed %-18s -> %s (%d passages, %d bytes billed, %.0f ms)\n",
			v.Name, ns, len(passages), ws.BytesWritten, ws.ClientMs)

		indexed = append(indexed, IndexedVariant{
			Spec:           v,
			Namespace:      ns,
			Passages:       len(passages),
			WriteBytes:     ws.BytesWritten,
			WriteMs:        ws.ClientMs,
			IndexEmbedToks: embToks,
			IndexEmbedMs:   embMs,
		})
	}
	return indexed, nil
}

// queryVariant runs one search against an indexed variant, returning the QueryResult + embedding telemetry.
func queryVariant(
	ctx context.Context,
	tp *TurbopufferClient,
	oa *OpenAIClient,
	iv IndexedVariant,
	query string,
	topK int,
) (QueryResult, float64, int, error) {
	var vec []float32
	var embedMs float64
	var embedToks int
	if iv.Spec.NeedsEmbed {
		var err error
		vec, embedToks, embedMs, err = oa.EmbedOne(ctx, defaultEmbedModel, query)
		if err != nil {
			return QueryResult{}, embedMs, embedToks, err
		}
	}

	var qr QueryResult
	var err error
	switch iv.Spec.Schema {
	case SchemaStreamBM25:
		qr, err = tp.QueryBM25(ctx, iv.Namespace, query, topK)
	case SchemaStreamBM25Tuned:
		qr, err = tp.QueryBM25Tuned(ctx, iv.Namespace, query, topK)
	case SchemaDense:
		qr, err = tp.QueryDense(ctx, iv.Namespace, vec, topK)
	case SchemaHybrid:
		qr, err = tp.QueryHybrid(ctx, iv.Namespace, query, vec, topK)
	default:
		return QueryResult{}, embedMs, embedToks, fmt.Errorf("unknown schema %q", iv.Spec.Schema)
	}
	return qr, embedMs, embedToks, err
}

func runRetrieve(
	ctx context.Context,
	tp *TurbopufferClient,
	oa *OpenAIClient,
	indexed []IndexedVariant,
	questions []Question,
	outPath string,
) ([]RetrieveRecord, error) {
	// Warm up each namespace cache with 3 queries before measuring so hot-cache latency is fair.
	for _, iv := range indexed {
		for _, wq := range []string{"Team plan pricing", "Scribe warranty", "API rate limit"} {
			_, _, _, _ = queryVariant(ctx, tp, oa, iv, wq, 5)
		}
	}

	// Interleave queries across variants in rotating order so network jitter is shared evenly.
	var records []RetrieveRecord
	for qi, q := range questions {
		for vi := range indexed {
			iv := indexed[(qi+vi)%len(indexed)]
			qr, embedMs, embedToks, err := queryVariant(ctx, tp, oa, iv, q.Question, 5)
			rec := RetrieveRecord{
				Variant:         iv.Spec.Name,
				QuestionID:      q.ID,
				Category:        q.Category,
				Query:           q.Question,
				ExpectedSources: q.ExpectedSources,
				EmbedMs:         embedMs,
				EmbedTokens:     embedToks,
			}
			if err != nil {
				rec.Error = err.Error()
			} else {
				rec.ClientMs = qr.ClientMs
				rec.ServerTotalMs = qr.ServerTotalMs
				rec.QueryExecMs = qr.QueryExecMs
				rec.TotalMs = embedMs + qr.ClientMs
				rec.CacheTemperature = qr.CacheTemperature
				rec.BytesQueried = qr.BytesQueried
				rec.BytesReturned = qr.BytesReturned
				rec.Metrics = ScoreRetrieval(q.ExpectedSources, qr.Docs)
				for _, d := range qr.Docs {
					rec.ReturnedSources = append(rec.ReturnedSources, SourceFile(d.Source))
					rec.ReturnedIDs = append(rec.ReturnedIDs, d.ID)
				}
			}
			records = append(records, rec)
		}
		if (qi+1)%10 == 0 || qi+1 == len(questions) {
			fmt.Fprintf(os.Stderr, "retrieve: %d/%d questions completed\n", qi+1, len(questions))
		}
	}

	if err := writeJSONL(outPath, records); err != nil {
		return nil, err
	}
	return records, nil
}

func writeJSONL[T any](path string, items []T) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	var b strings.Builder
	for _, item := range items {
		line, err := json.Marshal(item)
		if err != nil {
			return err
		}
		b.Write(line)
		b.WriteByte('\n')
	}
	return os.WriteFile(path, []byte(b.String()), 0o644)
}

func writeJSON(path string, v any) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(raw, '\n'), 0o644)
}

func makeRunID() string {
	return time.Now().UTC().Format("20060102-150405")
}
