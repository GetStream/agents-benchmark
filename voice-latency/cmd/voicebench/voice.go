package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// VoiceRecord is one measured voice call written as one JSON line to voice-<region>.jsonl.
type VoiceRecord struct {
	Timestamp       string  `json:"timestamp"`
	Region          string  `json:"region"`
	Framework       string  `json:"framework"`
	Index           int     `json:"index"`
	Warmup          bool    `json:"warmup"`
	QuestionID      string  `json:"question_id"`
	Category        string  `json:"category"`
	ClipMs          float64 `json:"clip_ms"`
	SetupMs         float64 `json:"setup_ms"`
	TTFAMs          float64 `json:"ttfa_ms"`
	ReplyDurationMs float64 `json:"reply_duration_ms"`
	TotalMs         float64 `json:"total_ms"`
	MaxGapMs        float64 `json:"max_gap_ms"`
	DroppedFrames   int     `json:"dropped_frames"`
	ICERTTMs        float64 `json:"ice_rtt_ms,omitempty"`
	SFURemoteIP     string  `json:"sfu_remote_ip,omitempty"`
	Reply           string  `json:"reply"`
	Passed          bool    `json:"passed"`
	Error           string  `json:"error,omitempty"`
}

func runVoice(args []string) error {
	flags := flag.NewFlagSet("voice", flag.ExitOnError)
	cfgPath := flags.String("config", "config.yaml", "config.yaml")
	qPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	audioDir := flags.String("audio", "audio", "directory of pre-synthesized 48 kHz WAV clips")
	host := flags.String("host", "127.0.0.1", "server VM IP hosting Stream router")
	region := flags.String("region", "local", "client region label")
	only := flags.String("only", "", "comma-separated subset of frameworks: stream,livekit")
	callsFlag := flags.Int("calls", 0, "override voice.calls from config.yaml")
	warmupFlag := flags.Int("warmup", -1, "override voice.warmup from config.yaml")
	outPath := flags.String("out", "voice.jsonl", "output JSONL file")
	appendOut := flags.Bool("append", false, "append to output JSONL file instead of truncating")
	_ = flags.Parse(args)

	cfg, err := loadConfig(*cfgPath)
	if err != nil {
		return err
	}
	if *callsFlag > 0 {
		cfg.Voice.Calls = *callsFlag
	}
	if *warmupFlag >= 0 {
		cfg.Voice.Warmup = *warmupFlag
	}
	questions, err := loadQuestions(*qPath, cfg.Voice.Categories)
	if err != nil {
		return err
	}

	clips := map[string][]int16{}
	for _, q := range questions {
		pcm, err := readWAV(filepath.Join(*audioDir, q.ID+".wav"))
		if err != nil {
			return fmt.Errorf("load clip %s: %w", q.ID, err)
		}
		clips[q.ID] = pcm
	}

	frameworks := []string{"stream", "livekit"}
	if *only != "" {
		frameworks = nil
		for _, part := range strings.Split(*only, ",") {
			if p := strings.TrimSpace(part); p != "" {
				frameworks = append(frameworks, p)
			}
		}
	}

	routerURL := fmt.Sprintf("http://%s:%d", *host, cfg.Ports.Stream)
	deepgramKey := os.Getenv("DEEPGRAM_API_KEY")

	if err := os.MkdirAll(filepath.Dir(*outPath), 0o755); err != nil && filepath.Dir(*outPath) != "." {
		return err
	}
	fileFlags := os.O_CREATE | os.O_WRONLY | os.O_TRUNC
	if *appendOut {
		fileFlags = os.O_CREATE | os.O_WRONLY | os.O_APPEND
	}
	outFile, err := os.OpenFile(*outPath, fileFlags, 0o644)
	if err != nil {
		return err
	}
	defer outFile.Close()
	enc := json.NewEncoder(outFile)

	// Interleave frameworks in alternating order so both share any provider latency drift.
	for i := 0; i < cfg.Voice.Calls; i++ {
		q := questions[i%len(questions)]
		clip := clips[q.ID]
		warmup := i < cfg.Voice.Warmup

		order := make([]string, len(frameworks))
		for j := range frameworks {
			order[j] = frameworks[(i+j)%len(frameworks)]
		}

		for _, fw := range order {
			rec := runOneVoiceCall(fw, routerURL, *region, i, warmup, q, clip, cfg, deepgramKey)
			if err := enc.Encode(rec); err != nil {
				return err
			}
			_ = outFile.Sync()
			tag := ""
			if warmup {
				tag = " [warmup]"
			}
			if rec.Error != "" {
				fmt.Printf("[%s #%02d%s] %-7s %s ERROR: %s\n", *region, i, tag, fw, q.ID, rec.Error)
			} else {
				fmt.Printf("[%s #%02d%s] %-7s %s setup=%.0fms ttfa=%.0fms total=%.0fms gap=%.0fms pass=%v reply=%q\n",
					*region, i, tag, fw, q.ID, rec.SetupMs, rec.TTFAMs, rec.TotalMs, rec.MaxGapMs, rec.Passed, truncate(rec.Reply, 70))
			}
		}
	}
	return nil
}

func runOneVoiceCall(fw, routerURL, region string, index int, warmup bool, q Question, clip []int16, cfg Config, deepgramKey string) VoiceRecord {
	rec := VoiceRecord{
		Timestamp:  time.Now().UTC().Format(time.RFC3339Nano),
		Region:     region,
		Framework:  fw,
		Index:      index,
		Warmup:     warmup,
		QuestionID: q.ID,
		Category:   q.Category,
		ClipMs:     float64(len(clip)) * 1000 / float64(sampleRate),
	}

	joinTimeout := time.Duration(cfg.Voice.JoinTimeoutSeconds) * time.Second
	if joinTimeout <= 0 {
		joinTimeout = 30 * time.Second
	}
	replyTimeout := time.Duration(cfg.Voice.ReplyTimeoutSeconds) * time.Second
	if replyTimeout <= 0 {
		replyTimeout = 20 * time.Second
	}

	joinCtx, joinCancel := context.WithTimeout(context.Background(), joinTimeout)
	var peer voicePeer
	var setupMs float64
	var err error
	switch fw {
	case "stream":
		peer, setupMs, err = openStreamVoiceSession(joinCtx, routerURL, cfg, index)
	case "livekit":
		peer, setupMs, err = openLiveKitVoiceSession(joinCtx, index)
	default:
		err = fmt.Errorf("unknown framework %q", fw)
	}
	joinCancel()
	rec.SetupMs = round1(setupMs)
	if err != nil {
		rec.Error = err.Error()
		return rec
	}
	defer peer.Close()

	silence := make([]int16, frameSamples)
	ticker := time.NewTicker(opusFrameDuration)
	defer ticker.Stop()

	// 1. Pre-speech silence so the SFU, jitter buffer, and Deepgram Flux stream are settled.
	preFrames := cfg.Voice.PreSpeechSilenceMs / frameMs
	for f := 0; f < preFrames; f++ {
		<-ticker.C
		if err := peer.SendPCM(silence); err != nil {
			rec.Error = fmt.Sprintf("pre-silence send: %v", err)
			return rec
		}
		drainAudio(peer.RecvAudio())
	}

	// 2. Stream the pre-recorded caller question clip at real-time 20 ms pacing.
	for off := 0; off < len(clip); off += frameSamples {
		<-ticker.C
		end := min(off+frameSamples, len(clip))
		chunk := make([]int16, frameSamples)
		copy(chunk, clip[off:end])
		if err := peer.SendPCM(chunk); err != nil {
			rec.Error = fmt.Sprintf("speech send: %v", err)
			return rec
		}
		drainAudio(peer.RecvAudio())
	}

	// Exact moment user finished speaking (last frame of spoken clip handed to WebRTC).
	speechEndedAt := time.Now()

	// 3. Keep sending silence while listening for agent's spoken reply.
	onsetNeeded := max(cfg.Voice.OnsetFrames, 1)
	quietEnd := time.Duration(cfg.Voice.QuietEndMs) * time.Millisecond
	if quietEnd <= 0 {
		quietEnd = 900 * time.Millisecond
	}

	var (
		consecutiveLoud int
		firstCandidate  time.Time
		startedAt       time.Time
		lastAudibleAt   time.Time
		maxGapMs        float64
		recorded        []int16
	)

	deadline := speechEndedAt.Add(replyTimeout)
	for {
		<-ticker.C
		if err := peer.SendPCM(silence); err != nil {
			rec.Error = fmt.Sprintf("listen silence send: %v", err)
			return rec
		}

		frames := drainAudioSlice(peer.RecvAudio())
		for _, fr := range frames {
			loud := frameRMS(fr.PCM) >= cfg.Voice.SpeechThreshold
			if !startedAt.IsZero() {
				recorded = append(recorded, fr.PCM...)
			}
			if loud {
				if startedAt.IsZero() {
					if consecutiveLoud == 0 {
						firstCandidate = fr.ReceivedAt
					}
					consecutiveLoud++
					if consecutiveLoud >= onsetNeeded {
						startedAt = firstCandidate
						lastAudibleAt = fr.ReceivedAt
						recorded = append(recorded, fr.PCM...)
					}
				} else {
					if gap := msBetween(lastAudibleAt, fr.ReceivedAt); gap > maxGapMs {
						maxGapMs = gap
					}
					lastAudibleAt = fr.ReceivedAt
				}
			} else if startedAt.IsZero() {
				consecutiveLoud = 0
			}
		}

		now := time.Now()
		if startedAt.IsZero() && now.After(deadline) {
			rec.Error = fmt.Sprintf("no agent audio within %s", replyTimeout)
			rec.DroppedFrames = peer.Dropped()
			return rec
		}
		if !startedAt.IsZero() && now.Sub(lastAudibleAt) >= quietEnd {
			break
		}
		if !startedAt.IsZero() && now.Sub(startedAt) > 30*time.Second {
			break
		}
	}

	rec.TTFAMs = round1(msBetween(speechEndedAt, startedAt))
	rec.ReplyDurationMs = round1(msBetween(startedAt, lastAudibleAt))
	rec.TotalMs = round1(msBetween(speechEndedAt, lastAudibleAt))
	rec.MaxGapMs = round1(maxGapMs)
	rec.DroppedFrames = peer.Dropped()
	stats := peer.Stats()
	rec.ICERTTMs = round1(stats.ICERTTMs)
	rec.SFURemoteIP = stats.RemoteIP

	// Brief trailing silence before closing.
	postFrames := cfg.Voice.PostReplySilenceMs / frameMs
	for f := 0; f < postFrames; f++ {
		<-ticker.C
		_ = peer.SendPCM(silence)
	}

	// Offline ASR verification (outside the latency timer) to check answer correctness.
	if deepgramKey != "" && len(recorded) > 0 {
		tctx, tcancel := context.WithTimeout(context.Background(), 20*time.Second)
		transcript, terr := transcribeWAV(tctx, recorded, deepgramKey)
		tcancel()
		if terr == nil {
			rec.Reply = strings.TrimSpace(transcript)
			rec.Passed = q.passed(rec.Reply)
		}
	}
	return rec
}

func drainAudio(ch <-chan audioFrame) {
	for {
		select {
		case _, ok := <-ch:
			if !ok {
				return
			}
		default:
			return
		}
	}
}

func drainAudioSlice(ch <-chan audioFrame) []audioFrame {
	var out []audioFrame
	for {
		select {
		case f, ok := <-ch:
			if !ok {
				return out
			}
			out = append(out, f)
		default:
			return out
		}
	}
}

func msSince(from time.Time) float64          { return msBetween(from, time.Now()) }
func msBetween(from, to time.Time) float64    { return float64(to.Sub(from).Microseconds()) / 1000.0 }
func round1(v float64) float64                { return float64(int64(v*10+0.5)) / 10.0 }

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n] + "..."
}
