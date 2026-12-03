package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// report prints the tables for REPORT.md from the raw results in a report directory:
// every *.jsonl of Records and every rtt*.json.
func report(args []string) error {
	flags := flag.NewFlagSet("report", flag.ExitOnError)
	dir := flags.String("dir", "", "the report directory")
	_ = flags.Parse(args)

	files, err := filepath.Glob(filepath.Join(*dir, "*.jsonl"))
	if err != nil {
		return err
	}
	var records []Record
	for _, path := range files {
		read, err := readLines[Record](path)
		if err != nil {
			return err
		}
		records = append(records, read...)
	}
	rttFiles, _ := filepath.Glob(filepath.Join(*dir, "rtt*.json"))
	var rtts []RTT
	for _, path := range rttFiles {
		read, err := readLines[RTT](path)
		if err != nil {
			return err
		}
		rtts = append(rtts, read...)
	}

	type key struct{ region, framework string }
	groups := map[key][]Record{}
	var keys []key
	for _, record := range records {
		k := key{record.Region, record.Framework}
		if _, seen := groups[k]; !seen {
			keys = append(keys, k)
		}
		groups[k] = append(groups[k], record)
	}
	slices.SortFunc(keys, func(a, b key) int {
		return strings.Compare(a.region+"/"+a.framework, b.region+"/"+b.framework)
	})

	fmt.Println("| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |")
	fmt.Println("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
	for _, k := range keys {
		var ttft, total, setup []float64
		measured, failed, passed := 0, 0, 0
		for _, record := range groups[k] {
			if record.Warmup {
				continue
			}
			measured++
			if record.Error != "" {
				failed++
				continue
			}
			if record.Passed {
				passed++
			}
			ttft = append(ttft, record.TTFTMs)
			total = append(total, record.TotalMs)
			setup = append(setup, record.SetupMs)
		}
		answered := measured - failed
		fmt.Printf("| %s | %s | %d | %d | %d/%d | %s | %s | %s | %s | %s |\n", k.region, k.framework, measured, failed, passed, answered,
			msCell(percentile(ttft, 50)), msCell(percentile(ttft, 95)), msCell(percentile(total, 50)), msCell(percentile(total, 95)),
			msCell(percentile(setup, 50)))
	}

	if len(rtts) > 0 {
		fmt.Println()
		fmt.Println("| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |")
		fmt.Println("| --- | --- | ---: | ---: | ---: | ---: |")
		for _, measured := range rtts {
			names := make([]string, 0, len(measured.TCPMs))
			for name := range measured.TCPMs {
				names = append(names, name)
			}
			slices.Sort(names)
			for _, name := range names {
				fmt.Printf("| %s | %s | %.1f ms | %.1f ms | %.1f ms | %d |\n", measured.Region, name,
					percentile(measured.TCPMs[name], 50), percentile(measured.TCPMs[name], 95), percentile(measured.HTTPMs[name], 50), len(measured.TCPMs[name]))
			}
		}
	}
	return nil
}

// rescore checks the saved replies of results files again with the current answer check
// and rewrites their passed fields in place. Nothing is sent to an agent.
func rescore(args []string) error {
	flags := flag.NewFlagSet("rescore", flag.ExitOnError)
	questionsPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	_ = flags.Parse(args)

	questions, err := loadQuestions(*questionsPath, []string{"knowledge", "tool", "skill", "refusal"})
	if err != nil {
		return err
	}
	byID := map[string]Question{}
	for _, question := range questions {
		byID[question.ID] = question
	}
	for _, path := range flags.Args() {
		records, err := readLines[Record](path)
		if err != nil {
			return err
		}
		var out bytes.Buffer
		encoder := json.NewEncoder(&out)
		for _, record := range records {
			question, ok := byID[record.QuestionID]
			if !ok {
				return fmt.Errorf("%s: no question %q", path, record.QuestionID)
			}
			if record.Error == "" {
				record.Passed = question.passed(record.Reply)
			}
			if err := encoder.Encode(record); err != nil {
				return err
			}
		}
		if err := os.WriteFile(path, out.Bytes(), 0o644); err != nil {
			return err
		}
	}
	return nil
}

func readLines[T any](path string) ([]T, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	var read []T
	scanner := bufio.NewScanner(file)
	scanner.Buffer(make([]byte, 0, 64*1024), 16*1024*1024)
	for scanner.Scan() {
		if strings.TrimSpace(scanner.Text()) == "" {
			continue
		}
		var value T
		if err := json.Unmarshal(scanner.Bytes(), &value); err != nil {
			return nil, fmt.Errorf("%s: %w", path, err)
		}
		read = append(read, value)
	}
	return read, scanner.Err()
}

// percentile is the nearest-rank percentile, NaN for no values.
func percentile(values []float64, p float64) float64 {
	if len(values) == 0 {
		return math.NaN()
	}
	sorted := slices.Clone(values)
	slices.Sort(sorted)
	rank := int(math.Ceil(p/100*float64(len(sorted)))) - 1
	return sorted[max(0, min(rank, len(sorted)-1))]
}

func msCell(value float64) string {
	if math.IsNaN(value) {
		return "n/a"
	}
	return fmt.Sprintf("%.0f ms", value)
}
