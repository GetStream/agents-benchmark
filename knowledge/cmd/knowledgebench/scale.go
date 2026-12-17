package main

import (
	"context"
	"fmt"
	"math"
	"math/rand/v2"
	"os"
	"strings"
)

// ScaleRecord is one line in scale.jsonl.
type ScaleRecord struct {
	ScalePassages    int     `json:"scale_passages"`
	Variant          string  `json:"variant"`
	QueryIndex       int     `json:"query_index"`
	Warmup           bool    `json:"warmup"`
	ClientMs         float64 `json:"client_ms"`
	ServerTotalMs    float64 `json:"server_total_ms"`
	QueryExecMs      float64 `json:"query_exec_ms"`
	CacheTemperature string  `json:"cache_temperature"`
	BytesQueried     int64   `json:"bytes_queried"`
	BytesReturned    int64   `json:"bytes_returned"`
	Results          int     `json:"results"`
	Error            string  `json:"error,omitempty"`
}

const scaleDim = 1536

// runScale benchmarks Turbopuffer query latency and billing scaling at 200, 2,000, and 10,000 passages.
// Synthetic filler passages use deterministic unit-normalized 1536-d vectors so we measure genuine
// Turbopuffer index/latency/billing scaling without spending OpenAI tokens on synthetic filler.
func runScale(
	ctx context.Context,
	tp *TurbopufferClient,
	runID string,
	basePassages []Passage,
	scales []int,
	queriesPerScale int,
	keepNamespaces bool,
	outPath string,
) ([]ScaleRecord, error) {
	if len(scales) == 0 {
		scales = []int{200, 2000, 10000}
	}
	if queriesPerScale <= 0 {
		queriesPerScale = 25
	}
	warmupCount := 5
	probeQueries := []string{
		"API rate limit per token on Business plan",
		"SAML SSO Okta SCIM provisioning error",
		"Scribe stylus nib replacement warranty Germany",
		"offline conflict banner KB-409 desktop sync",
		"Enterprise consolidated billing Net 30 wire transfer",
		"BYOK AWS KMS encryption key rotation audit log",
		"Confluence zip archive import limit 4 GB",
		"webhook HMAC SHA256 signature verification retry",
		"public link expiration password protection",
		"deleted workspace 30 day recovery backup purge",
	}

	variants := []struct {
		name   string
		schema SchemaMode
		hybrid bool
		dense  bool
	}{
		{name: "stream-bm25", schema: SchemaStreamBM25},
		{name: "turbopuffer-dense", schema: SchemaDense, dense: true},
		{name: "turbopuffer-hybrid", schema: SchemaHybrid, hybrid: true},
	}

	rng := rand.New(rand.NewPCG(42, 99))
	queryVecs := make([][]float32, len(probeQueries))
	for i := range probeQueries {
		queryVecs[i] = randomUnitVector(rng, scaleDim)
	}

	var records []ScaleRecord
	for _, target := range scales {
		passages := expandPassages(basePassages, target)
		vecs := make([][]float32, len(passages))
		for i := range passages {
			vecs[i] = randomUnitVector(rng, scaleDim)
		}

		for _, v := range variants {
			ns := fmt.Sprintf("kb-bench-scale-%s-%d-%s", runID, target, v.name)
			var upVecs [][]float32
			if v.dense || v.hybrid {
				upVecs = vecs
			}
			ws, err := tp.Upsert(ctx, ns, v.schema, passages, upVecs)
			if err != nil {
				return records, fmt.Errorf("scale upsert %d/%s: %w", target, v.name, err)
			}
			if !keepNamespaces {
				defer func(ns string) { _ = tp.Drop(context.Background(), ns) }(ns)
			}
			fmt.Fprintf(os.Stderr, "scale %5d %-18s: upserted %d passages (%d bytes billed, %.0f ms)\n",
				target, v.name, len(passages), ws.BytesWritten, ws.ClientMs)

			total := warmupCount + queriesPerScale
			for i := 0; i < total; i++ {
				qText := probeQueries[i%len(probeQueries)]
				qVec := queryVecs[i%len(queryVecs)]
				var qr QueryResult
				var qErr error
				switch {
				case v.hybrid:
					qr, qErr = tp.QueryHybrid(ctx, ns, qText, qVec, 5)
				case v.dense:
					qr, qErr = tp.QueryDense(ctx, ns, qVec, 5)
				default:
					qr, qErr = tp.QueryBM25(ctx, ns, qText, 5)
				}
				rec := ScaleRecord{
					ScalePassages: target,
					Variant:       v.name,
					QueryIndex:    i,
					Warmup:        i < warmupCount,
				}
				if qErr != nil {
					rec.Error = qErr.Error()
				} else {
					rec.ClientMs = qr.ClientMs
					rec.ServerTotalMs = qr.ServerTotalMs
					rec.QueryExecMs = qr.QueryExecMs
					rec.CacheTemperature = qr.CacheTemperature
					rec.BytesQueried = qr.BytesQueried
					rec.BytesReturned = qr.BytesReturned
					rec.Results = len(qr.Docs)
				}
				records = append(records, rec)
			}
		}
	}

	if err := writeJSONL(outPath, records); err != nil {
		return nil, err
	}
	return records, nil
}

func expandPassages(base []Passage, target int) []Passage {
	out := make([]Passage, 0, target)
	for i := 0; i < target; i++ {
		src := base[i%len(base)]
		if i < len(base) {
			out = append(out, src)
			continue
		}
		batch := i / len(base)
		text := fmt.Sprintf("## Archive Section %d\n\n%s\n\nRevision batch %d reference KB-ARC-%05d.",
			batch, strings.TrimSpace(src.Text), batch, i)
		out = append(out, Passage{
			ID:     fmt.Sprintf("scale-%05d", i),
			Text:   text,
			Source: fmt.Sprintf("archive-%03d/%s", batch, src.Source),
			File:   src.File,
		})
	}
	return out
}

func randomUnitVector(rng *rand.Rand, dim int) []float32 {
	v := make([]float32, dim)
	var sum float64
	for i := range v {
		x := rng.NormFloat64()
		v[i] = float32(x)
		sum += x * x
	}
	norm := float32(math.Sqrt(sum))
	if norm > 0 {
		for i := range v {
			v[i] /= norm
		}
	}
	return v
}
