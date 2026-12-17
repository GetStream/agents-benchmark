package main

import (
	"crypto/sha256"
	"encoding/base64"
	"math"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"
)

// Passage is one chunk stored in and retrieved from a knowledge base.
type Passage struct {
	ID     string `json:"id"`
	Text   string `json:"text"`
	Source string `json:"source"`
	File   string `json:"file"`
}

// Stream ingest constants — exact match with Vision-Agents acceleration/internal/knowledge/ingest.
const (
	DefaultChunk = 1200
	IDSeparator  = "#"
	maxID        = 63
	maxSource    = 256
	maxPageLabel = len(" > p. 99999-99999")
)

type Limits struct {
	MinChunk   int
	MaxHeading int
}

var DefaultLimits = Limits{MinChunk: 500, MaxHeading: 128}

var tableRule = regexp.MustCompile(`^\|( *:?-+:? *\|)+ *$`)

// SplitStream cuts one document using Stream's exact acceleration/internal/knowledge/ingest algorithm.
func SplitStream(name, content string, size int, limits Limits) []Passage {
	pieces := splitStream(name, content, max(size, limits.MinChunk), limits)
	docs := make([]Passage, 0, len(pieces))
	for i, p := range pieces {
		docs = append(docs, Passage{
			ID:     passageID(name, i),
			Text:   p.text,
			Source: p.source,
			File:   name,
		})
	}
	return docs
}

// SplitFixed cuts one document using a naive fixed-size overlapping character splitter
// (chunk=1000, overlap=200), matching the LangChain/eve baseline in chat-latency.
func SplitFixed(name, content string, size, overlap int) []Passage {
	content = strings.TrimSpace(content)
	if content == "" {
		return nil
	}
	if size <= 0 {
		size = 1000
	}
	if overlap < 0 || overlap >= size {
		overlap = 0
	}
	runes := []rune(content)
	var docs []Passage
	idx := 0
	for start := 0; start < len(runes); {
		end := min(start+size, len(runes))
		// Try to break cleanly on a newline or space in the last 15% of the window.
		if end < len(runes) {
			floor := start + int(float64(size)*0.85)
			for cut := end; cut > floor; cut-- {
				if runes[cut-1] == '\n' || runes[cut-1] == ' ' {
					end = cut
					break
				}
			}
		}
		text := strings.TrimSpace(string(runes[start:end]))
		if text != "" {
			docs = append(docs, Passage{
				ID:     passageID(name, idx),
				Text:   text,
				Source: name,
				File:   name,
			})
			idx++
		}
		if end >= len(runes) {
			break
		}
		next := end - overlap
		if next <= start {
			next = end
		}
		start = next
	}
	return docs
}

type rawPiece struct {
	source string
	text   string
}

func splitStream(name, content string, size int, limits Limits) []rawPiece {
	var passages []rawPiece
	var heading string
	var current strings.Builder
	held := false

	flush := func() {
		text := strings.TrimSpace(current.String())
		current.Reset()
		if !prose(text) {
			return
		}
		source := name
		if heading != "" {
			source += " > " + heading
		}
		passages = append(passages, rawPiece{source: source, text: text})
	}

	for _, block := range blocks(content) {
		if title, ok := headingOf(block); ok {
			flush()
			heading = cutAtRune(title, limits.MaxHeading)
			current.WriteString(block + "\n\n")
			held = prose(block)
			continue
		}
		for _, piece := range rows(block, size) {
			if held && current.Len()+len(piece) > size {
				flush()
				if heading != "" {
					current.WriteString("## " + heading + "\n\n")
				}
			}
			current.WriteString(piece + "\n\n")
			held = true
		}
	}
	flush()
	return passages
}

func rows(block string, size int) []string {
	if len(block) <= size || strings.HasPrefix(strings.TrimSpace(block), "```") {
		return []string{block}
	}
	lines := strings.Split(block, "\n")
	var header []string
	if len(lines) > 2 && strings.HasPrefix(lines[0], "|") && tableRule.MatchString(lines[1]) && len(lines[0])+len(lines[1]) < size/2 {
		header = lines[:2]
	}
	var pieces []string
	var current []string
	length := 0
	for i, line := range lines {
		if length > 0 && length+len(line) > size {
			pieces = append(pieces, strings.Join(current, "\n"))
			current, length = nil, 0
			if header != nil && i > len(header) {
				current = append(current, header...)
				length = len(header[0]) + len(header[1]) + 2
			}
		}
		current = append(current, line)
		length += len(line) + 1
	}
	if len(current) > 0 {
		pieces = append(pieces, strings.Join(current, "\n"))
	}
	return pieces
}

func blocks(content string) []string {
	var found []string
	var current []string
	fenced := false

	flush := func() {
		if text := strings.TrimSpace(strings.Join(current, "\n")); text != "" {
			found = append(found, text)
		}
		current = nil
	}

	for _, line := range strings.Split(content, "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "```") {
			fenced = !fenced
			current = append(current, line)
			continue
		}
		if !fenced && strings.TrimSpace(line) == "" {
			flush()
			continue
		}
		current = append(current, line)
	}
	flush()
	return found
}

func prose(text string) bool {
	for _, line := range strings.Split(text, "\n") {
		trimmed := strings.TrimSpace(line)
		if trimmed != "" && !strings.HasPrefix(trimmed, "#") {
			return true
		}
	}
	return false
}

func headingOf(block string) (string, bool) {
	first, _, _ := strings.Cut(block, "\n")
	trimmed := strings.TrimSpace(first)
	if !strings.HasPrefix(trimmed, "#") {
		return "", false
	}
	return strings.TrimSpace(strings.TrimLeft(trimmed, "#")), true
}

func cutAtRune(s string, maxBytes int) string {
	if maxBytes <= 0 {
		return ""
	}
	if len(s) <= maxBytes {
		return s
	}
	n := 0
	for i := range s {
		if i > maxBytes {
			break
		}
		n = i
	}
	if n == 0 && len(s) > 0 {
		_, size := utf8.DecodeRuneInString(s)
		if size <= maxBytes {
			return s[:size]
		}
		return ""
	}
	return s[:n]
}

func passageID(name string, index int) string {
	suffix := IDSeparator + strconv.Itoa(index)
	if len(name)+len(suffix) <= maxID {
		return name + suffix
	}
	sum := sha256.Sum256([]byte(name))
	return base64.RawURLEncoding.EncodeToString(sum[:]) + suffix
}

// ChunkStats summarizes structural quality of a chunking strategy across a corpus.
type ChunkStats struct {
	Strategy             string  `json:"strategy"`
	Files                int     `json:"files"`
	RawBytes             int     `json:"raw_bytes"`
	Passages             int     `json:"passages"`
	StoredBytes          int     `json:"stored_bytes"`
	SizeMultiple         float64 `json:"size_multiple"`
	MinBytes             int     `json:"min_bytes"`
	P50Bytes             int     `json:"p50_bytes"`
	P95Bytes             int     `json:"p95_bytes"`
	MaxBytes             int     `json:"max_bytes"`
	SplitCodeBlocks      int     `json:"split_code_blocks"`
	OrphanedTableChunks  int     `json:"orphaned_table_chunks"`
	ChunksWithHeading    int     `json:"chunks_with_heading"`
	HeadingCoverageRatio float64 `json:"heading_coverage_ratio"`
}

// AnalyzeChunks computes structural quality metrics for a set of passages.
func AnalyzeChunks(strategy string, files []CorpusFile, passages []Passage) ChunkStats {
	rawBytes := 0
	for _, f := range files {
		rawBytes += len(f.Content)
	}
	stats := ChunkStats{
		Strategy: strategy,
		Files:    len(files),
		RawBytes: rawBytes,
		Passages: len(passages),
	}
	if len(passages) == 0 {
		return stats
	}

	sizes := make([]int, 0, len(passages))
	for _, p := range passages {
		sizes = append(sizes, len(p.Text))
		stats.StoredBytes += len(p.ID) + len(p.Text) + len(p.Source)

		// Odd number of ``` fences in a passage means a fenced code block was split in half.
		fences := 0
		hasTableRow := false
		hasTableRule := false
		hasHeading := false
		for _, line := range strings.Split(p.Text, "\n") {
			trimmed := strings.TrimSpace(line)
			if strings.HasPrefix(trimmed, "```") {
				fences++
			}
			if strings.HasPrefix(trimmed, "#") {
				hasHeading = true
			}
			if strings.HasPrefix(trimmed, "|") && strings.HasSuffix(trimmed, "|") {
				if tableRule.MatchString(trimmed) {
					hasTableRule = true
				} else {
					hasTableRow = true
				}
			}
		}
		if fences%2 == 1 {
			stats.SplitCodeBlocks++
		}
		if hasTableRow && !hasTableRule {
			stats.OrphanedTableChunks++
		}
		if hasHeading {
			stats.ChunksWithHeading++
		}
	}

	slices.Sort(sizes)
	stats.MinBytes = sizes[0]
	stats.P50Bytes = sizes[int(math.Round(0.50*float64(len(sizes)-1)))]
	stats.P95Bytes = sizes[int(math.Round(0.95*float64(len(sizes)-1)))]
	stats.MaxBytes = sizes[len(sizes)-1]
	if rawBytes > 0 {
		stats.SizeMultiple = float64(stats.StoredBytes) / float64(rawBytes)
	}
	stats.HeadingCoverageRatio = float64(stats.ChunksWithHeading) / float64(len(passages))
	return stats
}
