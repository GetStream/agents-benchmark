package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(1)
	}
	cmd := os.Args[1]
	args := os.Args[2:]

	var err error
	switch cmd {
	case "chunk":
		err = cmdChunk(args)
	case "run":
		err = cmdRun(args)
	case "scale":
		err = cmdScale(args)
	case "rescore":
		err = cmdRescore(args)
	case "report":
		err = cmdReport(args)
	default:
		usage()
		os.Exit(1)
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `usage: knowledgebench <command> [flags]

commands:
  chunk   Analyze chunking quality locally (Stream ingest.Split vs fixed-size)
  run     Run full live benchmark (chunk + retrieve + e2e + optional scale + report)
  scale   Run Turbopuffer scale latency/billing stress test only (200 / 2k / 10k passages)
  report  Regenerate REPORT.md from raw JSONL files in a report directory`)
}

func cmdChunk(args []string) error {
	fs := flag.NewFlagSet("chunk", flag.ExitOnError)
	sharedDir := fs.String("shared", "../shared/knowledge", "path to shared/knowledge")
	corpusDir := fs.String("corpus", "./corpus", "path to extended corpus")
	out := fs.String("out", "", "optional JSON output path")
	_ = fs.Parse(args)

	files, err := LoadCorpus(*sharedDir, *corpusDir)
	if err != nil {
		return err
	}
	_, _, stats := buildPassages(files)
	for _, s := range stats {
		fmt.Printf("%-16s passages=%3d  multiple=%.2fx  p50=%4dB  p95=%4dB  max=%4dB  split_code=%d  orphan_tables=%d  headings=%.1f%%\n",
			s.Strategy, s.Passages, s.SizeMultiple, s.P50Bytes, s.P95Bytes, s.MaxBytes,
			s.SplitCodeBlocks, s.OrphanedTableChunks, s.HeadingCoverageRatio*100)
	}
	if *out != "" {
		return writeJSON(*out, stats)
	}
	return nil
}

func cmdRun(args []string) error {
	fs := flag.NewFlagSet("run", flag.ExitOnError)
	sharedDir := fs.String("shared", "../shared/knowledge", "path to shared/knowledge")
	corpusDir := fs.String("corpus", "./corpus", "path to extended corpus")
	questionsPath := fs.String("questions", "./questions.yaml", "path to questions.yaml")
	outDir := fs.String("out", filepath.Join("reports", time.Now().UTC().Format("2006-01-02")), "report output directory")
	region := fs.String("region", tpDefaultRegion, "Turbopuffer region")
	chatModel := fs.String("model", defaultChatModel, "OpenAI chat model for E2E track")
	skipE2E := fs.Bool("skip-e2e", false, "skip Track 3 (E2E agent RAG)")
	skipScale := fs.Bool("skip-scale", false, "skip Track 4 (scale latency/billing)")
	concurrency := fs.Int("concurrency", 4, "concurrent E2E agent turns")
	keepNamespaces := fs.Bool("keep-namespaces", false, "do not delete scratch Turbopuffer namespaces on exit")
	e2eVariantsFlag := fs.String("e2e-variants", "stream-bm25,stream-bm25-tuned,turbopuffer-hybrid,fixed-dense", "comma-separated variants for E2E track")
	_ = fs.Parse(args)

	ctx := context.Background()
	tp, err := NewTurbopufferClient(os.Getenv("TURBOPUFFER_API_KEY"), *region)
	if err != nil {
		return err
	}
	oa, err := NewOpenAIClient(os.Getenv("OPENAI_API_KEY"))
	if err != nil {
		return err
	}

	files, err := LoadCorpus(*sharedDir, *corpusDir)
	if err != nil {
		return err
	}
	questions, err := LoadQuestions(*questionsPath)
	if err != nil {
		return err
	}
	streamPassages, fixedPassages, chunkStats := buildPassages(files)
	fmt.Fprintf(os.Stderr, "loaded %d corpus files (%d stream passages, %d fixed passages) and %d questions\n",
		len(files), len(streamPassages), len(fixedPassages), len(questions))

	runID := makeRunID()
	indexed, err := indexVariants(ctx, tp, oa, runID, allVariants, streamPassages, fixedPassages)
	if !*keepNamespaces {
		defer func() {
			for _, iv := range indexed {
				if derr := tp.Drop(context.Background(), iv.Namespace); derr != nil {
					fmt.Fprintf(os.Stderr, "warn: drop %s: %v\n", iv.Namespace, derr)
				}
			}
		}()
	}
	if err != nil {
		return err
	}

	summary := IndexSummary{
		Timestamp:   time.Now().UTC().Format(time.RFC3339),
		Region:      *region,
		EmbedModel:  defaultEmbedModel,
		ChatModel:   *chatModel,
		ChunkStats:  chunkStats,
		IndexStats:  indexed,
		CorpusFiles: len(files),
		Questions:   len(questions),
	}
	if err := writeJSON(filepath.Join(*outDir, "chunking.json"), summary); err != nil {
		return err
	}

	fmt.Fprintln(os.Stderr, "\n=== Track 2: Direct Retrieval (5 variants x 60 queries) ===")
	if _, err := runRetrieve(ctx, tp, oa, indexed, questions, filepath.Join(*outDir, "retrieve.jsonl")); err != nil {
		return err
	}

	if !*skipE2E {
		wantE2E := map[string]bool{}
		for _, s := range strings.Split(*e2eVariantsFlag, ",") {
			if name := strings.TrimSpace(s); name != "" {
				wantE2E[name] = true
			}
		}
		var e2eIndexed []IndexedVariant
		for _, iv := range indexed {
			if wantE2E[iv.Spec.Name] {
				e2eIndexed = append(e2eIndexed, iv)
			}
		}
		fmt.Fprintf(os.Stderr, "\n=== Track 3: End-to-End Agent RAG (%d variants x %d questions, model=%s) ===\n",
			len(e2eIndexed), len(questions), *chatModel)
		if _, err := runE2E(ctx, tp, oa, *chatModel, e2eIndexed, questions, *concurrency, filepath.Join(*outDir, "e2e.jsonl")); err != nil {
			return err
		}
	}

	if !*skipScale {
		fmt.Fprintln(os.Stderr, "\n=== Track 4: Scale Latency & Billing (200 / 2,000 / 10,000 passages) ===")
		if _, err := runScale(ctx, tp, runID, streamPassages, []int{200, 2000, 10000}, 25, *keepNamespaces, filepath.Join(*outDir, "scale.jsonl")); err != nil {
			return err
		}
	}

	md, err := generateReport(*outDir)
	if err != nil {
		return err
	}
	fmt.Printf("\nReport written to %s\n\n%s", filepath.Join(*outDir, "REPORT.md"), md)
	return nil
}

func cmdScale(args []string) error {
	fs := flag.NewFlagSet("scale", flag.ExitOnError)
	sharedDir := fs.String("shared", "../shared/knowledge", "path to shared/knowledge")
	corpusDir := fs.String("corpus", "./corpus", "path to extended corpus")
	outDir := fs.String("out", filepath.Join("reports", time.Now().UTC().Format("2006-01-02")), "report output directory")
	region := fs.String("region", tpDefaultRegion, "Turbopuffer region")
	queries := fs.Int("queries", 25, "measured queries per scale/variant")
	keepNamespaces := fs.Bool("keep-namespaces", false, "keep scratch namespaces")
	_ = fs.Parse(args)

	tp, err := NewTurbopufferClient(os.Getenv("TURBOPUFFER_API_KEY"), *region)
	if err != nil {
		return err
	}
	files, err := LoadCorpus(*sharedDir, *corpusDir)
	if err != nil {
		return err
	}
	streamPassages, _, _ := buildPassages(files)
	if _, err := runScale(context.Background(), tp, makeRunID(), streamPassages, []int{200, 2000, 10000}, *queries, *keepNamespaces, filepath.Join(*outDir, "scale.jsonl")); err != nil {
		return err
	}
	_, err = generateReport(*outDir)
	return err
}

func cmdReport(args []string) error {
	fs := flag.NewFlagSet("report", flag.ExitOnError)
	dir := fs.String("dir", "", "report directory")
	_ = fs.Parse(args)
	if *dir == "" {
		return fmt.Errorf("-dir is required")
	}
	md, err := generateReport(*dir)
	if err != nil {
		return err
	}
	fmt.Print(md)
	return nil
}

func cmdRescore(args []string) error {
	fs := flag.NewFlagSet("rescore", flag.ExitOnError)
	dir := fs.String("dir", "", "report directory containing e2e.jsonl")
	questionsPath := fs.String("questions", "./questions.yaml", "path to questions.yaml")
	_ = fs.Parse(args)
	if *dir == "" {
		return fmt.Errorf("-dir is required")
	}
	questions, err := LoadQuestions(*questionsPath)
	if err != nil {
		return err
	}
	byID := make(map[string]Question, len(questions))
	for _, q := range questions {
		byID[q.ID] = q
	}
	e2ePath := filepath.Join(*dir, "e2e.jsonl")
	recs, err := readJSONL[E2ERecord](e2ePath)
	if err != nil {
		return err
	}
	for i := range recs {
		if recs[i].Error != "" {
			continue
		}
		if q, ok := byID[recs[i].QuestionID]; ok {
			recs[i].Passed, recs[i].FailReason = CheckAnswer(recs[i].Reply, q.Expect)
		}
	}
	if err := writeJSONL(e2ePath, recs); err != nil {
		return err
	}
	md, err := generateReport(*dir)
	if err != nil {
		return err
	}
	fmt.Print(md)
	return nil
}
