package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"math"
	"math/rand"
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

		hasSetupSplit := false
		for _, r := range voiceRecs {
			if !r.Warmup && (r.SetupAPIMs > 0 || r.SetupRTCMs > 0) {
				hasSetupSplit = true
				break
			}
		}

		fmt.Println("### Voice Agent Time to First Audio (TTFA)")
		fmt.Println()
		if hasSetupSplit {
			fmt.Println("| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Setup API p50 | Setup RTC p50 | Max pause p95 |")
			fmt.Println("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
		} else {
			fmt.Println("| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max pause p95 |")
			fmt.Println("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
		}
		for _, k := range keys {
			var ttfa, total, setup, setupAPI, setupRTC, maxGap []float64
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
				if r.SetupAPIMs > 0 || r.SetupRTCMs > 0 {
					setupAPI = append(setupAPI, r.SetupAPIMs)
					setupRTC = append(setupRTC, r.SetupRTCMs)
				}
				maxGap = append(maxGap, r.MaxGapMs)
			}
			ok := measured - failed
			if hasSetupSplit {
				fmt.Printf("| %s | %s | %d | %d | %d/%d | %s | %s | %s | %s | %s | %s | %s | %s |\n",
					k.region, k.framework, measured, failed, passed, ok,
					msCell(percentile(ttfa, 50)), msCell(mean(ttfa)), msCell(percentile(ttfa, 95)),
					msCell(percentile(total, 50)), msCell(percentile(setup, 50)),
					msCell(percentile(setupAPI, 50)), msCell(percentile(setupRTC, 50)),
					msCell(percentile(maxGap, 95)))
			} else {
				fmt.Printf("| %s | %s | %d | %d | %d/%d | %s | %s | %s | %s | %s | %s |\n",
					k.region, k.framework, measured, failed, passed, ok,
					msCell(percentile(ttfa, 50)), msCell(mean(ttfa)), msCell(percentile(ttfa, 95)),
					msCell(percentile(total, 50)), msCell(percentile(setup, 50)), msCell(percentile(maxGap, 95)))
			}
		}

		// Deterministic paired bootstrap 95% CIs for LiveKit - Stream TTFA (positive = Stream faster).
		regions, byRegion, pooledPairs := matchVoicePairs(voiceRecs)
		if len(pooledPairs) > 0 {
			fmt.Println()
			fmt.Println("### Voice TTFA Difference (LiveKit − Stream, 95% Paired Bootstrap CI)")
			fmt.Println()
			fmt.Println("Matched by region and call index. Positive values mean Stream is faster; negative values mean LiveKit is faster.")
			fmt.Println()
			fmt.Println("| Scope | Paired N | Median diff (95% CI) | Mean diff (95% CI) |")
			fmt.Println("| --- | ---: | ---: | ---: |")
			rng := rand.New(rand.NewSource(42))
			for _, reg := range regions {
				pairs := byRegion[reg]
				if len(pairs) == 0 {
					continue
				}
				medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, func(v []float64) float64 { return percentile(v, 50) })
				avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, mean)
				fmt.Printf("| %s | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
					reg, len(pairs), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
			}
			if len(regions) > 1 {
				medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pooledPairs, func(v []float64) float64 { return percentile(v, 50) })
				avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pooledPairs, mean)
				fmt.Printf("| **pooled** | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
					len(pooledPairs), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
			}
		}
	}

	if len(rtcRecs) > 0 {
		type key struct{ region, media, framework string }
		groups := map[key][]RTCRecord{}
		var keys []key
		type joinKey struct{ region, framework string }
		joinGroups := map[joinKey][]RTCRecord{}
		var joinKeys []joinKey
		hasLocalDecode := false

		for _, r := range rtcRecs {
			if r.Media == "setup" {
				continue
			}
			if r.Media == "join" {
				jk := joinKey{r.Region, r.Framework}
				if _, ok := joinGroups[jk]; !ok {
					joinKeys = append(joinKeys, jk)
				}
				joinGroups[jk] = append(joinGroups[jk], r)
				continue
			}
			if r.LocalDecodeMs != nil || r.OneWayNetEstMs != nil || r.NetRTTEstMs != nil {
				hasLocalDecode = true
			}
			k := key{r.Region, r.Media, r.Framework}
			if _, ok := groups[k]; !ok {
				keys = append(keys, k)
			}
			groups[k] = append(groups[k], r)
		}

		if len(joinKeys) > 0 {
			slices.SortFunc(joinKeys, func(a, b joinKey) int {
				return strings.Compare(regionRank(a.region)+"/"+a.framework, regionRank(b.region)+"/"+b.framework)
			})
			fmt.Println()
			fmt.Println("### RTC Connection Setup (Independent Interleaved Join + Subscribe Trials)")
			fmt.Println()
			fmt.Println("| Region | Vendor | Trials | Errors | Join p50 | Subscribe p50 | Join+Sub p50 | Join+Sub p95 | ICE RTT p50 |")
			fmt.Println("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
			for _, jk := range joinKeys {
				var joins, subs, totals, ice []float64
				measured, failed := 0, 0
				for _, r := range joinGroups[jk] {
					if r.Warmup {
						continue
					}
					measured++
					if r.Error != "" {
						failed++
						continue
					}
					joins = append(joins, r.JoinMs)
					subs = append(subs, r.SubscribeMs)
					total := r.JoinSubscribeMs
					if total == 0 {
						total = r.JoinMs + r.SubscribeMs
					}
					totals = append(totals, total)
					if r.ICERTTMs > 0 {
						ice = append(ice, r.ICERTTMs)
					}
				}
				fmt.Printf("| %s | %s | %d | %d | %s | %s | %s | %s | %s |\n",
					jk.region, jk.framework, measured, failed,
					msCell(percentile(joins, 50)), msCell(percentile(subs, 50)),
					msCell(percentile(totals, 50)), msCell(percentile(totals, 95)),
					msCell1(percentile(ice, 50)))
			}
		}

		if len(keys) > 0 {
			slices.SortFunc(keys, func(a, b key) int {
				return strings.Compare(regionRank(a.region)+"/"+a.media+"/"+a.framework, regionRank(b.region)+"/"+b.media+"/"+b.framework)
			})

			fmt.Println()
			fmt.Println("### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)")
			fmt.Println()
			if hasLocalDecode {
				fmt.Println("| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Local decode | Est. 1-way net avg | ICE RTT |")
				fmt.Println("| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
			} else {
				fmt.Println("| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |")
				fmt.Println("| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
			}
			for _, k := range keys {
				var rtt, oneWay, oneWayNet, localDec, ice []float64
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
					if r.LocalDecodeMs != nil {
						localDec = append(localDec, *r.LocalDecodeMs)
					}
					if r.OneWayNetEstMs != nil {
						oneWayNet = append(oneWayNet, *r.OneWayNetEstMs)
					}
					if r.OneWayEstMs > 0 {
						oneWay = append(oneWay, r.OneWayEstMs)
					}
				}
				if hasLocalDecode {
					fmt.Printf("| %s | %s | %s | %d | %d | %s | %s | %s | %s | %s | %s |\n",
						k.region, k.media, k.framework, measured, failed,
						msCell1(mean(rtt)), msCell1(percentile(rtt, 50)), msCell1(percentile(rtt, 95)),
						msCell1(percentile(localDec, 50)), msCell1(mean(oneWayNet)), msCell1(percentile(ice, 50)))
				} else {
					fmt.Printf("| %s | %s | %s | %d | %d | %s | %s | %s | %s | %s | %s | %s |\n",
						k.region, k.media, k.framework, measured, failed,
						msCell1(mean(rtt)), msCell1(percentile(rtt, 50)), msCell1(percentile(rtt, 95)),
						msCell1(mean(oneWay)), msCell(joinMs), msCell(subMs), msCell1(percentile(ice, 50)))
				}
			}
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

type ttfaPair struct {
	stream  float64
	livekit float64
}

// matchVoicePairs pairs successful non-warmup Stream and LiveKit voice calls by (region, index)
// in deterministic sorted order.
func matchVoicePairs(recs []VoiceRecord) ([]string, map[string][]ttfaPair, []ttfaPair) {
	type pairKey struct {
		region string
		index  int
	}
	type slot struct {
		streamCount  int
		livekitCount int
		streamQ      string
		livekitQ     string
		pair         ttfaPair
	}
	slots := map[pairKey]*slot{}
	for _, r := range recs {
		if r.Warmup || r.Error != "" {
			continue
		}
		k := pairKey{region: r.Region, index: r.Index}
		s := slots[k]
		if s == nil {
			s = &slot{}
			slots[k] = s
		}
		switch r.Framework {
		case "stream":
			s.streamCount++
			s.streamQ = r.QuestionID
			s.pair.stream = r.TTFAMs
		case "livekit":
			s.livekitCount++
			s.livekitQ = r.QuestionID
			s.pair.livekit = r.TTFAMs
		}
	}

	var keys []pairKey
	for k, s := range slots {
		if s.streamCount == 1 && s.livekitCount == 1 && s.streamQ == s.livekitQ {
			keys = append(keys, k)
		}
	}
	slices.SortFunc(keys, func(a, b pairKey) int {
		if c := strings.Compare(regionRank(a.region), regionRank(b.region)); c != 0 {
			return c
		}
		return a.index - b.index
	})

	regionSet := map[string]bool{}
	var regions []string
	byRegion := map[string][]ttfaPair{}
	var pooled []ttfaPair
	for _, k := range keys {
		p := slots[k].pair
		if !regionSet[k.region] {
			regionSet[k.region] = true
			regions = append(regions, k.region)
		}
		byRegion[k.region] = append(byRegion[k.region], p)
		pooled = append(pooled, p)
	}
	return regions, byRegion, pooled
}

// bootstrapPairedDiffCI returns the point estimate and 95% paired bootstrap percentile CI
// for stat(livekit) - stat(stream), resampling matched pairs together.
func bootstrapPairedDiffCI(rng *rand.Rand, pairs []ttfaPair, stat func([]float64) float64) (diff, lo, hi float64) {
	n := len(pairs)
	origA := make([]float64, n)
	origB := make([]float64, n)
	for i, p := range pairs {
		origA[i] = p.stream
		origB[i] = p.livekit
	}
	diff = stat(origB) - stat(origA)
	const iters = 2000
	sa := make([]float64, n)
	sb := make([]float64, n)
	diffs := make([]float64, iters)
	for i := 0; i < iters; i++ {
		for j := 0; j < n; j++ {
			idx := rng.Intn(n)
			sa[j] = pairs[idx].stream
			sb[j] = pairs[idx].livekit
		}
		diffs[i] = stat(sb) - stat(sa)
	}
	return diff, percentile(diffs, 2.5), percentile(diffs, 97.5)
}

func percentile(values []float64, p float64) float64 {
	if len(values) == 0 {
		return math.NaN()
	}
	if len(values) == 1 {
		return values[0]
	}
	sorted := slices.Clone(values)
	slices.Sort(sorted)
	p = max(0, min(p, 100))
	pos := (p / 100.0) * float64(len(sorted)-1)
	lo := int(math.Floor(pos))
	hi := int(math.Ceil(pos))
	if lo == hi {
		return sorted[lo]
	}
	return sorted[lo] + (pos-float64(lo))*(sorted[hi]-sorted[lo])
}

func msCell(v float64) string {
	if math.IsNaN(v) {
		return "n/a"
	}
	return fmt.Sprintf("%.0f ms", v)
}

func msCell1(v float64) string {
	if math.IsNaN(v) {
		return "n/a"
	}
	return fmt.Sprintf("%.1f ms", v)
}
