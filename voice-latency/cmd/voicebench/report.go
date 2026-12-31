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
			measured, failed, passed, verified, asrErrors, notScored, earlyReplies, truncated := 0, 0, 0, 0, 0, 0, 0, 0
			for _, r := range groups[k] {
				if r.Warmup {
					continue
				}
				measured++
				if r.Error != "" {
					failed++
					continue
				}
				switch r.AnswerStatus {
				case "asr_error":
					asrErrors++
				case "not_scored":
					notScored++
				case "passed":
					verified++
					passed++
				case "failed":
					verified++
				default:
					// Legacy records have no answer_status; count non-error calls as verified.
					verified++
					if r.Passed {
						passed++
					}
				}
				if r.EarlyReply {
					earlyReplies++
				}
				if r.Truncated {
					truncated++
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
			answerCell := fmt.Sprintf("%d/%d", passed, verified)
			if asrErrors > 0 {
				answerCell += fmt.Sprintf(" (%d asr err)", asrErrors)
			} else if notScored > 0 && verified == 0 {
				answerCell = "n/a"
			}
			if hasSetupSplit {
				fmt.Printf("| %s | %s | %d | %d | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n",
					k.region, k.framework, measured, failed, answerCell,
					msCell(percentile(ttfa, 50)), msCell(mean(ttfa)), msCell(percentile(ttfa, 95)),
					msCell(percentile(total, 50)), msCell(percentile(setup, 50)),
					msCell(percentile(setupAPI, 50)), msCell(percentile(setupRTC, 50)),
					msCell(percentile(maxGap, 95)))
			} else {
				fmt.Printf("| %s | %s | %d | %d | %s | %s | %s | %s | %s | %s | %s |\n",
					k.region, k.framework, measured, failed, answerCell,
					msCell(percentile(ttfa, 50)), msCell(mean(ttfa)), msCell(percentile(ttfa, 95)),
					msCell(percentile(total, 50)), msCell(percentile(setup, 50)), msCell(percentile(maxGap, 95)))
			}
			if earlyReplies > 0 || truncated > 0 {
				fmt.Printf("  <!-- %s %s: early=%d truncated=%d -->\n", k.region, k.framework, earlyReplies, truncated)
			}
		}

		// Deterministic stratified paired bootstrap 95% CIs for LiveKit - Stream (positive = Stream faster).
		regions, byRegion, pooledPairs, audit := matchVoicePairs(voiceRecs)
		if len(pooledPairs) > 0 {
			fmt.Println()
			fmt.Println("### Voice TTFA Difference (LiveKit − Stream, 95% Paired Bootstrap CI)")
			fmt.Println()
			fmt.Println("Matched by region, call index, and question. Positive values mean Stream is faster; negative values mean LiveKit is faster.")
			fmt.Println()
			fmt.Println("| Scope | Paired N | Diff of medians (95% CI) | Median paired diff (95% CI) | Mean diff (95% CI) |")
			fmt.Println("| --- | ---: | ---: | ---: | ---: |")
			rng := rand.New(rand.NewSource(42))
			for _, reg := range regions {
				pairs := byRegion[reg]
				if len(pairs) == 0 {
					continue
				}
				medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, diffOfMedians)
				pmedDiff, pmedLo, pmedHi := bootstrapPairedDiffCI(rng, pairs, medianPairedDiff)
				avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, diffOfMeans)
				fmt.Printf("| %s | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
					reg, len(pairs), medDiff, medLo, medHi, pmedDiff, pmedLo, pmedHi, avgDiff, avgLo, avgHi)
			}
			if len(regions) > 1 {
				medDiff, medLo, medHi := bootstrapStratifiedPairedDiffCI(rng, regions, byRegion, diffOfMedians)
				pmedDiff, pmedLo, pmedHi := bootstrapStratifiedPairedDiffCI(rng, regions, byRegion, medianPairedDiff)
				avgDiff, avgLo, avgHi := bootstrapStratifiedPairedDiffCI(rng, regions, byRegion, diffOfMeans)
				fmt.Printf("| **pooled** | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
					len(pooledPairs), medDiff, medLo, medHi, pmedDiff, pmedLo, pmedHi, avgDiff, avgLo, avgHi)
			}
			if audit.streamOnly > 0 || audit.livekitOnly > 0 || audit.errored > 0 || audit.ambiguous > 0 {
				fmt.Printf("\nPairing audit: %d matched, %d stream-only, %d livekit-only, %d errored, %d ambiguous.\n",
					audit.matched, audit.streamOnly, audit.livekitOnly, audit.errored, audit.ambiguous)
			}

			setupRegions, setupByRegion, setupPooled := matchVoiceSetupPairs(voiceRecs)
			if len(setupPooled) > 0 {
				fmt.Println()
				fmt.Println("### Voice Setup Difference (LiveKit − Stream, 95% Paired Bootstrap CI)")
				fmt.Println()
				fmt.Println("| Scope | Paired N | Diff of medians (95% CI) | Mean diff (95% CI) |")
				fmt.Println("| --- | ---: | ---: | ---: |")
				for _, reg := range setupRegions {
					pairs := setupByRegion[reg]
					if len(pairs) == 0 {
						continue
					}
					medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, diffOfMedians)
					avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, diffOfMeans)
					fmt.Printf("| %s | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
						reg, len(pairs), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
				}
				if len(setupRegions) > 1 {
					medDiff, medLo, medHi := bootstrapStratifiedPairedDiffCI(rng, setupRegions, setupByRegion, diffOfMedians)
					avgDiff, avgLo, avgHi := bootstrapStratifiedPairedDiffCI(rng, setupRegions, setupByRegion, diffOfMeans)
					fmt.Printf("| **pooled** | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
						len(setupPooled), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
				}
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
		var setupErrors []RTCRecord
		hasLocalDecode := false

		for _, r := range rtcRecs {
			if r.Media == "setup" {
				setupErrors = append(setupErrors, r)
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

		if len(setupErrors) > 0 {
			fmt.Println()
			fmt.Println("### RTC Setup Errors")
			fmt.Println()
			fmt.Println("| Region | Vendor | Error |")
			fmt.Println("| --- | --- | --- |")
			for _, r := range setupErrors {
				fmt.Printf("| %s | %s | %s |\n", r.Region, r.Framework, strings.ReplaceAll(r.Error, "|", "\\|"))
			}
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
			jRegions, jByRegion, jPooled := matchRTCJoinPairs(rtcRecs)
			if len(jPooled) > 0 {
				fmt.Println()
				fmt.Println("### RTC Join + Subscribe Difference (LiveKit − Stream, 95% Paired Bootstrap CI)")
				fmt.Println()
				fmt.Println("| Scope | Paired N | Diff of medians (95% CI) | Mean diff (95% CI) |")
				fmt.Println("| --- | ---: | ---: | ---: |")
				rng := rand.New(rand.NewSource(42))
				for _, reg := range jRegions {
					pairs := jByRegion[reg]
					if len(pairs) == 0 {
						continue
					}
					medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, diffOfMedians)
					avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, diffOfMeans)
					fmt.Printf("| %s | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
						reg, len(pairs), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
				}
				if len(jRegions) > 1 {
					medDiff, medLo, medHi := bootstrapStratifiedPairedDiffCI(rng, jRegions, jByRegion, diffOfMedians)
					avgDiff, avgLo, avgHi := bootstrapStratifiedPairedDiffCI(rng, jRegions, jByRegion, diffOfMeans)
					fmt.Printf("| **pooled** | %d | %+.0f ms ([%+.0f, %+.0f]) | %+.0f ms ([%+.0f, %+.0f]) |\n",
						len(jPooled), medDiff, medLo, medHi, avgDiff, avgLo, avgHi)
				}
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
				fmt.Println("| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Local decode | Approx. 1-way | ICE RTT |")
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
		rawLines, err := readJSONL[map[string]json.RawMessage](path)
		if err != nil {
			return err
		}
		for i, m := range rawLines {
			if _, isRTC := m["media"]; isRTC {
				return fmt.Errorf("%s:%d: refuses to rescore RTC JSONL (contains \"media\" field)", path, i+1)
			}
			if _, ok := m["question_id"]; !ok {
				return fmt.Errorf("%s:%d: missing required voice field \"question_id\"", path, i+1)
			}
			if _, ok := m["framework"]; !ok {
				return fmt.Errorf("%s:%d: missing required voice field \"framework\"", path, i+1)
			}
		}
		var out bytes.Buffer
		enc := json.NewEncoder(&out)
		for _, m := range rawLines {
			var qid, errStr, reply, status string
			_ = json.Unmarshal(m["question_id"], &qid)
			_ = json.Unmarshal(m["error"], &errStr)
			_ = json.Unmarshal(m["reply"], &reply)
			_ = json.Unmarshal(m["answer_status"], &status)
			if q, ok := byID[qid]; ok && errStr == "" && status != "asr_error" && status != "not_scored" && reply != "" {
				passed := q.passed(reply)
				bPassed, _ := json.Marshal(passed)
				m["passed"] = bPassed
				st := "failed"
				if passed {
					st = "passed"
				}
				bStatus, _ := json.Marshal(st)
				m["answer_status"] = bStatus
			}
			if err := enc.Encode(m); err != nil {
				return err
			}
		}
		dir := filepath.Dir(path)
		tmp, err := os.CreateTemp(dir, ".rescore-*.tmp")
		if err != nil {
			return err
		}
		tmpName := tmp.Name()
		if _, err := tmp.Write(out.Bytes()); err != nil {
			tmp.Close()
			_ = os.Remove(tmpName)
			return err
		}
		if err := tmp.Sync(); err != nil {
			tmp.Close()
			_ = os.Remove(tmpName)
			return err
		}
		if err := tmp.Close(); err != nil {
			_ = os.Remove(tmpName)
			return err
		}
		if err := os.Chmod(tmpName, 0o644); err != nil {
			_ = os.Remove(tmpName)
			return err
		}
		if err := os.Rename(tmpName, path); err != nil {
			_ = os.Remove(tmpName)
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

type pairAudit struct {
	matched     int
	streamOnly  int
	livekitOnly int
	errored     int
	ambiguous   int
}

const bootstrapIters = 10000

func diffOfMedians(pairs []ttfaPair) float64 {
	s := make([]float64, len(pairs))
	lk := make([]float64, len(pairs))
	for i, p := range pairs {
		s[i] = p.stream
		lk[i] = p.livekit
	}
	return percentile(lk, 50) - percentile(s, 50)
}

func medianPairedDiff(pairs []ttfaPair) float64 {
	d := make([]float64, len(pairs))
	for i, p := range pairs {
		d[i] = p.livekit - p.stream
	}
	return percentile(d, 50)
}

func diffOfMeans(pairs []ttfaPair) float64 {
	s := make([]float64, len(pairs))
	lk := make([]float64, len(pairs))
	for i, p := range pairs {
		s[i] = p.stream
		lk[i] = p.livekit
	}
	return mean(lk) - mean(s)
}

// matchVoicePairs pairs successful non-warmup Stream and LiveKit voice calls by (region, index)
// in deterministic sorted order, excluding duplicate or mismatched-question slots.
func matchVoicePairs(recs []VoiceRecord) ([]string, map[string][]ttfaPair, []ttfaPair, pairAudit) {
	return matchVoiceMetricPairs(recs, func(r VoiceRecord) float64 { return r.TTFAMs })
}

func matchVoiceSetupPairs(recs []VoiceRecord) ([]string, map[string][]ttfaPair, []ttfaPair) {
	regions, byRegion, pooled, _ := matchVoiceMetricPairs(recs, func(r VoiceRecord) float64 { return r.SetupMs })
	return regions, byRegion, pooled
}

func matchVoiceMetricPairs(recs []VoiceRecord, metric func(VoiceRecord) float64) ([]string, map[string][]ttfaPair, []ttfaPair, pairAudit) {
	type pairKey struct {
		region string
		index  int
	}
	type slot struct {
		streamCount  int
		livekitCount int
		streamQ      string
		livekitQ     string
		hasError     bool
		pair         ttfaPair
	}
	slots := map[pairKey]*slot{}
	for _, r := range recs {
		if r.Warmup {
			continue
		}
		k := pairKey{region: r.Region, index: r.Index}
		s := slots[k]
		if s == nil {
			s = &slot{}
			slots[k] = s
		}
		if r.Error != "" {
			s.hasError = true
			continue
		}
		switch r.Framework {
		case "stream":
			s.streamCount++
			s.streamQ = r.QuestionID
			s.pair.stream = metric(r)
		case "livekit":
			s.livekitCount++
			s.livekitQ = r.QuestionID
			s.pair.livekit = metric(r)
		}
	}

	var keys []pairKey
	var audit pairAudit
	for k, s := range slots {
		if s.hasError {
			audit.errored++
			continue
		}
		if s.streamCount == 1 && s.livekitCount == 1 && s.streamQ == s.livekitQ {
			keys = append(keys, k)
			audit.matched++
		} else if s.streamCount > 1 || s.livekitCount > 1 || (s.streamCount == 1 && s.livekitCount == 1 && s.streamQ != s.livekitQ) {
			audit.ambiguous++
		} else if s.streamCount > 0 {
			audit.streamOnly++
		} else if s.livekitCount > 0 {
			audit.livekitOnly++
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
	return regions, byRegion, pooled, audit
}

func matchRTCJoinPairs(recs []RTCRecord) ([]string, map[string][]ttfaPair, []ttfaPair) {
	type pairKey struct {
		region string
		index  int
	}
	type slot struct {
		streamCount  int
		livekitCount int
		pair         ttfaPair
	}
	slots := map[pairKey]*slot{}
	for _, r := range recs {
		if r.Media != "join" || r.Warmup || r.Error != "" {
			continue
		}
		k := pairKey{region: r.Region, index: r.Index}
		s := slots[k]
		if s == nil {
			s = &slot{}
			slots[k] = s
		}
		total := r.JoinSubscribeMs
		if total == 0 {
			total = r.JoinMs + r.SubscribeMs
		}
		switch r.Framework {
		case "stream":
			s.streamCount++
			s.pair.stream = total
		case "livekit":
			s.livekitCount++
			s.pair.livekit = total
		}
	}
	var keys []pairKey
	for k, s := range slots {
		if s.streamCount == 1 && s.livekitCount == 1 {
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
// for stat(pairs), resampling matched pairs together.
func bootstrapPairedDiffCI(rng *rand.Rand, pairs []ttfaPair, stat func([]ttfaPair) float64) (diff, lo, hi float64) {
	n := len(pairs)
	diff = stat(pairs)
	sample := make([]ttfaPair, n)
	diffs := make([]float64, bootstrapIters)
	for i := 0; i < bootstrapIters; i++ {
		for j := 0; j < n; j++ {
			sample[j] = pairs[rng.Intn(n)]
		}
		diffs[i] = stat(sample)
	}
	return diff, percentile(diffs, 2.5), percentile(diffs, 97.5)
}

// bootstrapStratifiedPairedDiffCI resamples matched pairs within each region independently
// so regional weights are preserved in the pooled confidence interval.
func bootstrapStratifiedPairedDiffCI(rng *rand.Rand, regions []string, byRegion map[string][]ttfaPair, stat func([]ttfaPair) float64) (diff, lo, hi float64) {
	total := 0
	for _, r := range regions {
		total += len(byRegion[r])
	}
	all := make([]ttfaPair, 0, total)
	for _, r := range regions {
		all = append(all, byRegion[r]...)
	}
	diff = stat(all)
	sample := make([]ttfaPair, total)
	diffs := make([]float64, bootstrapIters)
	for i := 0; i < bootstrapIters; i++ {
		off := 0
		for _, r := range regions {
			rp := byRegion[r]
			rn := len(rp)
			for j := 0; j < rn; j++ {
				sample[off+j] = rp[rng.Intn(rn)]
			}
			off += rn
		}
		diffs[i] = stat(sample)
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
