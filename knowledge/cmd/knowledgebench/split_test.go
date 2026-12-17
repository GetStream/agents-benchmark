package main

import (
	"math"
	"strconv"
	"strings"
	"testing"
)

func TestSplitStreamRepeatsTableHeaderAndHeading(t *testing.T) {
	var sb strings.Builder
	sb.WriteString("## Audit Events\n\n| Code | Meaning |\n| --- | --- |\n")
	for i := 0; i < 40; i++ {
		sb.WriteString("| event.code." + strconv.Itoa(i) + " | Detailed description of audit trigger number " + strconv.Itoa(i) + " |\n")
	}

	passages := SplitStream("audit.md", sb.String(), 600, DefaultLimits)
	if len(passages) < 3 {
		t.Fatalf("expected >=3 passages, got %d", len(passages))
	}
	for i, p := range passages {
		if !strings.Contains(p.Text, "| Code | Meaning |\n| --- | --- |") {
			t.Errorf("passage %d missing repeated table header:\n%s", i, p.Text)
		}
		if p.Source != "audit.md > Audit Events" {
			t.Errorf("passage %d source = %q, want %q", i, p.Source, "audit.md > Audit Events")
		}
	}
}

func TestSplitStreamKeepsFencedCodeWhole(t *testing.T) {
	doc := "## Verify\n\n```go\nfunc verify() bool {\n\n\treturn true\n}\n```\n"
	passages := SplitStream("webhooks.md", doc, DefaultChunk, DefaultLimits)
	if len(passages) != 1 {
		t.Fatalf("expected 1 passage, got %d", len(passages))
	}
	stats := AnalyzeChunks("stream", []CorpusFile{{Name: "webhooks.md", Content: doc}}, passages)
	if stats.SplitCodeBlocks != 0 {
		t.Fatalf("expected 0 split code blocks, got %d", stats.SplitCodeBlocks)
	}
}

func TestScoreRetrievalMultiDoc(t *testing.T) {
	returned := []ScoredDoc{
		{ID: "a#0", Source: "shipping.md > Shipping", Score: 3.1},
		{ID: "a#1", Source: "shipping.md > EU", Score: 2.5},
		{ID: "b#0", Source: "other.md > Misc", Score: 1.9},
		{ID: "c#0", Source: "returns-and-warranty.md > Warranty", Score: 1.4},
	}
	m := ScoreRetrieval([]string{"shipping.md", "returns-and-warranty.md"}, returned)
	if m.HitAt1 != 1.0 {
		t.Errorf("HitAt1 = %v, want 1.0", m.HitAt1)
	}
	if m.RecallAt3 != 0.5 {
		t.Errorf("RecallAt3 = %v, want 0.5", m.RecallAt3)
	}
	if m.RecallAt5 != 1.0 || m.FullRecall5 != 1.0 {
		t.Errorf("RecallAt5=%v FullRecall5=%v, want 1.0/1.0", m.RecallAt5, m.FullRecall5)
	}
	if m.MRRAt5 != 1.0 {
		t.Errorf("MRRAt5 = %v, want 1.0", m.MRRAt5)
	}
	// Relevant docs at ranks 1 and 4 -> DCG = 1/log2(2) + 1/log2(5), IDCG = 1/log2(2) + 1/log2(3)
	wantNDCG := (1.0 + 1.0/math.Log2(5)) / (1.0 + 1.0/math.Log2(3))
	if math.Abs(m.NDCGAt5-wantNDCG) > 1e-6 {
		t.Errorf("NDCGAt5 = %v, want %v", m.NDCGAt5, wantNDCG)
	}
}

func TestFuseRRF(t *testing.T) {
	bm25 := []ScoredDoc{{ID: "a"}, {ID: "b"}, {ID: "c"}}
	dense := []ScoredDoc{{ID: "b"}, {ID: "d"}, {ID: "a"}}
	fused := FuseRRF([][]ScoredDoc{bm25, dense}, 60.0, 3)
	if len(fused) != 3 {
		t.Fatalf("len = %d, want 3", len(fused))
	}
	// b is rank 2 + rank 1 -> 1/62 + 1/61; a is rank 1 + rank 3 -> 1/61 + 1/63 -> b > a
	if fused[0].ID != "b" || fused[1].ID != "a" {
		t.Errorf("got order %s, %s; want b, a", fused[0].ID, fused[1].ID)
	}
}

func TestCorpusAndQuestionsValidate(t *testing.T) {
	files, err := LoadCorpus("../../../shared/knowledge", "../../corpus")
	if err != nil {
		t.Fatalf("LoadCorpus: %v", err)
	}
	if len(files) != 45 {
		t.Fatalf("expected 45 corpus files (33 shared + 12 extended), got %d", len(files))
	}
	fileSet := map[string]bool{}
	for _, f := range files {
		fileSet[f.Name] = true
	}

	questions, err := LoadQuestions("../../questions.yaml")
	if err != nil {
		t.Fatalf("LoadQuestions: %v", err)
	}
	if len(questions) != 60 {
		t.Fatalf("expected 60 questions, got %d", len(questions))
	}
	for _, q := range questions {
		for _, src := range q.ExpectedSources {
			if !fileSet[src] {
				t.Errorf("question %s references unknown source %q", q.ID, src)
			}
		}
	}
}

func TestCheckAnswerNormalizesCurlyQuotes(t *testing.T) {
	ok, reason := CheckAnswer("Kitebase’s documentation doesn’t cover HIPAA BAAs, so I can’t confirm.", Expectation{Unanswerable: true})
	if !ok {
		t.Fatalf("expected abstention pass, got fail: %s", reason)
	}
	ok, reason = CheckAnswer("A subpage can’t widen access beyond its parent.", Expectation{MustContainAny: []string{"can't widen"}})
	if !ok {
		t.Fatalf("expected curly quote match, got fail: %s", reason)
	}
}
