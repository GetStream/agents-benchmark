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

func report(args []string) error {
	flags := flag.NewFlagSet("report", flag.ExitOnError)
	dir := flags.String("dir", "", "report directory")
	_ = flags.Parse(args)

	voiceFiles, _ := filepath.Glob(filepath.Join(*dir, "voice-*.jsonl"))
	var voiceRecs []VoiceRecord
	for _, path := range voiceFiles {
		read, err := readJSONL[VoiceRecord](path)
		if err != nil {
			return err
		}
		voiceRecs = append(voiceRecs, read...)
	}

	rtcFiles, _ := filepath.Glob(filepath.Join(*dir, "rtc-*.jsonl"))
	var rtcRecs []RTCRecord
	for _, path := range rtcFiles {
		read, err := readJSONL[RTCRecord](path)
		if err != nil {
			return err
		}
		rtcRecs = append(rtcRecs, read...)
	}

	if len(voiceRecs) > 0 {
		type key struct{ region, framework string }
		groups := map[key][]VoiceRecord{}
		var keys []key
		for _, r := range voiceRecs {
			k := key{r.Region, r.Framework}
			if _, ok := groups[k]; !ok {
				keys = append(keys, k)
			}
			groups[k] = append(groups[k], r)
		}
		slices.SortFunc(keys, func(a, b key) int {
			return strings.Compare(regionRank(a.region)+"/"+a.framework, regionRank(b.region)+"/"+b.framework)
		})

		fmt.Println("### Voice Agent Time to First Audio (TTFA)")
		fmt.Println()
		fmt.Println("| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |")
		fmt.Println("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
		for _, k := range keys {
			var ttfa, total, setup, maxGap []float64
			measured, failed, passed := 0, 0, 0
			for _, r := range groups[k] {
				if r.Warmup {
					continue
				}
				measured++
				if r.Error != "" {
					failed++
					continue
				}
				if r.Passed {
					passed++
				}
				ttfa = append(ttfa, r.TTFAMs)
				total = append(total, r.TotalMs)
				setup = append(setup, r.SetupMs)
				maxGap = append(maxGap, r.MaxGapMs)
			}
			ok := measured - failed
			fmt.Printf("| %s | %s | %d | %d | %d/%d | %s | %s | %s | %s | %s | %s |\n",
				k.region, k.framework, measured, failed, passed, ok,
				msCell(percentile(ttfa, 50)), msCell(mean(ttfa)), msCell(percentile(ttfa, 95)),
				msCell(percentile(total, 50)), msCell(percentile(setup, 50)), msCell(percentile(maxGap, 95)))
		}
	}

	if len(rtcRecs) > 0 {
		type key struct{ region, media, framework string }
		groups := map[key][]RTCRecord{}
		var keys []key
		for _, r := range rtcRecs {
			if r.Media == "setup" {
				continue
			}
			k := key{r.Region, r.Media, r.Framework}
			if _, ok := groups[k]; !ok {
				keys = append(keys, k)
			}
			groups[k] = append(groups[k], r)
		}
		slices.SortFunc(keys, func(a, b key) int {
			return strings.Compare(regionRank(a.region)+"/"+a.media+"/"+a.framework, regionRank(b.region)+"/"+b.media+"/"+b.framework)
		})

		fmt.Println()
		fmt.Println("### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)")
		fmt.Println()
		fmt.Println("| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |")
		fmt.Println("| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
		for _, k := range keys {
			var rtt, oneWay, ice []float64
			var joinMs, subMs float64
			measured, failed := 0, 0
			for _, r := range groups[k] {
				if r.Warmup {
					continue
				}
				measured++
				if r.JoinMs > 0 {
					joinMs = r.JoinMs
				}
				if r.SubscribeMs > 0 {
					subMs = r.SubscribeMs
				}
				if r.ICERTTMs > 0 {
					ice = append(ice, r.ICERTTMs)
				}
				if r.Error != "" {
					failed++
					continue
				}
				rtt = append(rtt, r.RoundTripMs)
				oneWay = append(oneWay, r.OneWayEstMs)
			}
			fmt.Printf("| %s | %s | %s | %d | %d | %s | %s | %s | %s | %s | %s | %s |\n",
				k.region, k.media, k.framework, measured, failed,
				msCell1(mean(rtt)), msCell1(percentile(rtt, 50)), msCell1(percentile(rtt, 95)),
				msCell1(mean(oneWay)), msCell(joinMs), msCell(subMs), msCell1(percentile(ice, 50)))
		}
	}
	return nil
}

func rescore(args []string) error {
	flags := flag.NewFlagSet("rescore", flag.ExitOnError)
	qPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	_ = flags.Parse(args)

	questions, err := loadQuestions(*qPath, nil)
	if err != nil {
		return err
	}
	byID := map[string]Question{}
	for _, q := range questions {
		byID[q.ID] = q
	}
	for _, path := range flags.Args() {
		recs, err := readJSONL[VoiceRecord](path)
		if err != nil {
			return err
		}
		var out bytes.Buffer
		enc := json.NewEncoder(&out)
		for _, r := range recs {
			if q, ok := byID[r.QuestionID]; ok && r.Error == "" {
				r.Passed = q.passed(r.Reply)
			}
			if err := enc.Encode(r); err != nil {
				return err
			}
		}
		if err := os.WriteFile(path, out.Bytes(), 0o644); err != nil {
			return err
		}
	}
	return nil
}

func regionRank(r string) string {
	switch r {
	case "us-east4":
		return "1-us-east4"
	case "us-west2":
		return "2-us-west2"
	case "europe-west4":
		return "3-europe-west4"
	default:
		return "9-" + r
	}
}

func readJSONL[T any](path string) ([]T, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []T
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 16*1024*1024)
	for sc.Scan() {
		if strings.TrimSpace(sc.Text()) == "" {
			continue
		}
		var v T
		if err := json.Unmarshal(sc.Bytes(), &v); err != nil {
			return nil, fmt.Errorf("%s: %w", path, err)
		}
		out = append(out, v)
	}
	return out, sc.Err()
}

func mean(values []float64) float64 {
	if len(values) == 0 {
		return math.NaN()
	}
	var sum float64
	for _, v := range values {
		sum += v
	}
	return sum / float64(len(values))
}

func percentile(values []float64, p float64) float64 {
	if len(values) == 0 {
		return math.NaN()
	}
	sorted := slices.Clone(values)
	slices.Sort(sorted)
	rank := int(math.Ceil(p/100*float64(len(sorted)))) - 1
	return sorted[max(0, min(rank, len(sorted)-1))]
}

func msCell(v float64) string {
	if math.IsNaN(v) || v == 0 {
		return "n/a"
	}
	return fmt.Sprintf("%.0f ms", v)
}

func msCell1(v float64) string {
	if math.IsNaN(v) || v == 0 {
		return "n/a"
	}
	return fmt.Sprintf("%.1f ms", v)
}
