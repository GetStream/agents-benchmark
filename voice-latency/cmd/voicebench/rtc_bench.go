package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"time"
)

// RTCRecord is one audio or video RTC media-plane probe (sender -> Cloud SFU -> receiver
// on the same client host, zero clock skew), or one independent join+subscribe trial
// when Media == "join".
type RTCRecord struct {
	Timestamp       string  `json:"timestamp"`
	Region          string  `json:"region"`
	Framework       string  `json:"framework"`
	Media           string  `json:"media"` // "audio", "video", "join", or "setup"
	Index           int     `json:"index"`
	Warmup          bool    `json:"warmup"`
	JoinMs          float64 `json:"join_ms,omitempty"`
	SubscribeMs     float64 `json:"subscribe_ms,omitempty"`
	JoinSubscribeMs float64 `json:"join_subscribe_ms,omitempty"`
	RoundTripMs     float64  `json:"round_trip_ms"`
	LocalDecodeMs   *float64 `json:"local_decode_ms,omitempty"`
	NetRTTEstMs     *float64 `json:"net_rtt_est_ms,omitempty"`
	OneWayNetEstMs  *float64 `json:"one_way_net_est_ms,omitempty"`
	OneWayEstMs     float64  `json:"one_way_est_ms,omitempty"` // Legacy field (raw RTT/2); omitted on new runs.
	ICERTTMs         float64  `json:"ice_rtt_ms,omitempty"`
	SFURemoteIP      string   `json:"sfu_remote_ip,omitempty"`
	ICECandidateType string   `json:"ice_candidate_type,omitempty"`
	Error            string   `json:"error,omitempty"`
}

func runRTC(args []string) error {
	flags := flag.NewFlagSet("rtc", flag.ExitOnError)
	cfgPath := flags.String("config", "config.yaml", "config.yaml")
	region := flags.String("region", "local", "client region label")
	only := flags.String("only", "", "comma-separated subset of frameworks: stream,livekit")
	probesFlag := flags.Int("probes", 0, "override rtc.probes from config.yaml")
	joinOnly := flags.Bool("join-only", false, "run independent join+subscribe trials instead of media probes")
	joinTrialsFlag := flags.Int("join-trials", 0, "override rtc.join_trials from config.yaml")
	indexFlag := flags.Int("index", -1, "run a single join trial index (with -join-only) for cross-binary interleaving")
	outPath := flags.String("out", "rtc.jsonl", "output JSONL file")
	appendOut := flags.Bool("append", false, "append to output JSONL file instead of truncating")
	_ = flags.Parse(args)

	cfg, err := loadConfig(*cfgPath)
	if err != nil {
		return err
	}
	if *probesFlag > 0 {
		cfg.RTC.Probes = *probesFlag
	}
	if *joinTrialsFlag > 0 {
		cfg.RTC.JoinTrials = *joinTrialsFlag
	}
	if err := cfg.Validate(); err != nil {
		return err
	}
	frameworks, err := resolveFrameworks(*only)
	if err != nil {
		return err
	}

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
	var retErr error
	defer func() {
		if cerr := outFile.Close(); cerr != nil && retErr == nil {
			retErr = cerr
		}
	}()
	enc := json.NewEncoder(outFile)

	if *joinOnly {
		trials := cfg.RTC.JoinTrials
		startIdx, endIdx := 0, trials
		if *indexFlag >= 0 {
			startIdx, endIdx = *indexFlag, *indexFlag+1
		}
		for i := startIdx; i < endIdx; i++ {
			warmup := i < cfg.RTC.JoinWarmup
			order := make([]string, len(frameworks))
			for j := range frameworks {
				order[j] = frameworks[(i+j)%len(frameworks)]
			}
			for _, fw := range order {
				rec := runOneRTCJoinTrial(fw, *region, i, warmup, cfg)
				if err := enc.Encode(rec); err != nil {
					retErr = err
					return retErr
				}
				if err := outFile.Sync(); err != nil {
					retErr = err
					return retErr
				}
				tag := ""
				if warmup {
					tag = " [warmup]"
				}
				if rec.Error != "" {
					fmt.Printf("[%s join #%02d%s] %-7s ERROR: %s\n", *region, i, tag, fw, rec.Error)
				} else {
					fmt.Printf("[%s join #%02d%s] %-7s join=%.0fms sub=%.0fms total=%.0fms ice=%.1fms\n",
						*region, i, tag, fw, rec.JoinMs, rec.SubscribeMs, rec.JoinSubscribeMs, rec.ICERTTMs)
				}
			}
		}
		return retErr
	}

	for _, fw := range frameworks {
		fmt.Printf("[%s] starting RTC audio & video probes for %s...\n", *region, fw)
		recs, err := runVendorRTCProbes(fw, *region, cfg)
		if err != nil {
			rec := RTCRecord{
				Timestamp: time.Now().UTC().Format(time.RFC3339Nano),
				Region:    *region,
				Framework: fw,
				Media:     "setup",
				Error:     err.Error(),
			}
			if eerr := enc.Encode(rec); eerr != nil {
				retErr = eerr
				return retErr
			}
			if serr := outFile.Sync(); serr != nil {
				retErr = serr
				return retErr
			}
			fmt.Printf("[%s] %s RTC ERROR: %v\n", *region, fw, err)
			continue
		}
		for _, r := range recs {
			if err := enc.Encode(r); err != nil {
				retErr = err
				return retErr
			}
		}
		if err := outFile.Sync(); err != nil {
			retErr = err
			return retErr
		}
	}
	return retErr
}

type rtcProbePair struct {
	sendAudioHook  func(pcm []int16, onSend func(time.Time)) error
	recvAudio      func() <-chan audioFrame
	videoSrc       *videoSource
	recvVideo      func() <-chan videoFrame
	setVideoDecode func(enabled bool)
	stats          func() rtcStats
	joinMs         float64
	subMs          float64
	closeFn        func()
}

func runOneRTCJoinTrial(fw, region string, index int, warmup bool, cfg Config) RTCRecord {
	rec := RTCRecord{
		Timestamp: time.Now().UTC().Format(time.RFC3339Nano),
		Region:    region,
		Framework: fw,
		Media:     "join",
		Index:     index,
		Warmup:    warmup,
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	pair, err := openRTCProbePair(ctx, fw, cfg)
	cancel()
	if err != nil {
		rec.Error = err.Error()
		return rec
	}
	defer pair.closeFn()
	// Give ICE RTT stats a moment to populate if available before tearing down.
	st := pair.stats()
	if st.ICERTTMs == 0 {
		time.Sleep(150 * time.Millisecond)
		st = pair.stats()
	}
	rec.JoinMs = round1(pair.joinMs)
	rec.SubscribeMs = round1(pair.subMs)
	rec.JoinSubscribeMs = round1(pair.joinMs + pair.subMs)
	rec.ICERTTMs = round1(st.ICERTTMs)
	rec.SFURemoteIP = st.RemoteIP
	rec.ICECandidateType = combinedCandidateType(st)
	return rec
}

func openRTCProbePair(ctx context.Context, fw string, cfg Config) (*rtcProbePair, error) {
	switch fw {
	case "stream":
		return openStreamRTCProbePair(ctx, cfg)
	case "livekit":
		return openLiveKitRTCProbePair(ctx, cfg)
	default:
		return nil, fmt.Errorf("unknown framework %q", fw)
	}
}

func runVendorRTCProbes(fw, region string, cfg Config) ([]RTCRecord, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	pair, err := openRTCProbePair(ctx, fw, cfg)
	cancel()
	if err != nil {
		return nil, err
	}
	defer pair.closeFn()

	silence := make([]int16, frameSamples)
	pulseFrames := max(cfg.RTC.AudioPulseMs/frameMs, 1)
	pulse := toneSamples(frameSamples, 1000, 14000)

	// Let both tracks flow for 1 second so DTLS/SRTP, jitter buffers, and ICE stats settle.
	settleTicker := time.NewTicker(opusFrameDuration)
	for i := 0; i < 50; i++ {
		<-settleTicker.C
		_ = pair.sendAudioHook(silence, nil)
		drainAudio(pair.recvAudio())
		drainVideo(pair.recvVideo())
	}
	settleTicker.Stop()

	stats := pair.stats()
	fmt.Printf("[%s] %s RTC pair ready: join=%.0fms sub=%.0fms ice_rtt=%.1fms sfu_ip=%s\n",
		region, fw, pair.joinMs, pair.subMs, stats.ICERTTMs, stats.RemoteIP)

	var records []RTCRecord
	probeTimeout := time.Duration(cfg.RTC.ProbeTimeoutMs) * time.Millisecond
	if probeTimeout <= 0 {
		probeTimeout = 3 * time.Second
	}
	interval := time.Duration(cfg.RTC.ProbeIntervalMs) * time.Millisecond
	if interval <= 0 {
		interval = 500 * time.Millisecond
	}

	// Disable receiver VP8 decode before calibrating local decode times and running audio
	// probes so pure-Go VP8 decoding cannot skew calibration or contend with audio timing
	// (RTP packets continue to be drained).
	if pair.setVideoDecode != nil {
		pair.setVideoDecode(false)
	}

	audioDecodeMs := measureLocalOpusDecodeMs(pulse)
	videoDecodeMs := measureLocalVP8DecodeMs()

	// --- 1. Audio RTC latency probes ---
	const (
		initialSilenceFrames     = 10
		minTrailingSilenceFrames = 5 // 100 ms so the 40 ms pulse tail clears before the next probe.
	)
	var nextPulseAt time.Time
	audioTicker := time.NewTicker(opusFrameDuration)
	defer audioTicker.Stop()
	for i := 0; i < cfg.RTC.Probes; i++ {
		// Schedule successive pulses relative to the prior sentAt so cadence does not depend on RTT.
		if nextPulseAt.IsZero() {
			for s := 0; s < initialSilenceFrames; s++ {
				<-audioTicker.C
				_ = pair.sendAudioHook(silence, nil)
				drainAudio(pair.recvAudio())
			}
		} else {
			for s := 0; s < minTrailingSilenceFrames || time.Now().Before(nextPulseAt.Add(-opusFrameDuration)); s++ {
				<-audioTicker.C
				_ = pair.sendAudioHook(silence, nil)
				drainAudio(pair.recvAudio())
			}
		}

		sentCh := make(chan time.Time, 1)
		var sendErr error
		for p := 0; p < pulseFrames; p++ {
			<-audioTicker.C
			var hook func(time.Time)
			if p == 0 {
				hook = func(t time.Time) { sentCh <- t }
			}
			if err := pair.sendAudioHook(pulse, hook); err != nil {
				sendErr = err
				break
			}
		}

		audioDec := round1(audioDecodeMs)
		if sendErr != nil {
			st := pair.stats()
			records = append(records, RTCRecord{
				Timestamp:        time.Now().UTC().Format(time.RFC3339Nano),
				Region:           region,
				Framework:        fw,
				Media:            "audio",
				Index:            i,
				Warmup:           i < cfg.RTC.Warmup,
				JoinMs:           round1(pair.joinMs),
				SubscribeMs:      round1(pair.subMs),
				JoinSubscribeMs:  round1(pair.joinMs + pair.subMs),
				LocalDecodeMs:    &audioDec,
				ICERTTMs:         round1(st.ICERTTMs),
				SFURemoteIP:      st.RemoteIP,
				ICECandidateType: combinedCandidateType(st),
				Error:            fmt.Sprintf("audio pulse send failed: %v", sendErr),
			})
			nextPulseAt = time.Now().Add(interval)
			continue
		}

		var sentAt time.Time
		select {
		case sentAt = <-sentCh:
		case <-time.After(500 * time.Millisecond):
			st := pair.stats()
			records = append(records, RTCRecord{
				Timestamp:        time.Now().UTC().Format(time.RFC3339Nano),
				Region:           region,
				Framework:        fw,
				Media:            "audio",
				Index:            i,
				Warmup:           i < cfg.RTC.Warmup,
				JoinMs:           round1(pair.joinMs),
				SubscribeMs:      round1(pair.subMs),
				JoinSubscribeMs:  round1(pair.joinMs + pair.subMs),
				LocalDecodeMs:    &audioDec,
				ICERTTMs:         round1(st.ICERTTMs),
				SFURemoteIP:      st.RemoteIP,
				ICECandidateType: combinedCandidateType(st),
				Error:            "audio pulse send hook timed out",
			})
			nextPulseAt = time.Now().Add(interval)
			continue
		}

		nextPulseAt = sentAt.Add(interval)
		deadline := sentAt.Add(probeTimeout)
		var recvAt time.Time
		for time.Now().Before(deadline) {
			<-audioTicker.C
			_ = pair.sendAudioHook(silence, nil)
			frames := drainAudioSlice(pair.recvAudio())
			for _, fr := range frames {
				if !fr.ReceivedAt.Before(sentAt) && frameRMS(fr.PCM) >= cfg.RTC.AudioThreshold {
					recvAt = fr.ReceivedAt
					break
				}
			}
			if !recvAt.IsZero() {
				break
			}
		}

		st := pair.stats()
		rec := RTCRecord{
			Timestamp:        time.Now().UTC().Format(time.RFC3339Nano),
			Region:           region,
			Framework:        fw,
			Media:            "audio",
			Index:            i,
			Warmup:           i < cfg.RTC.Warmup,
			JoinMs:           round1(pair.joinMs),
			SubscribeMs:      round1(pair.subMs),
			JoinSubscribeMs:  round1(pair.joinMs + pair.subMs),
			LocalDecodeMs:    &audioDec,
			ICERTTMs:         round1(st.ICERTTMs),
			SFURemoteIP:      st.RemoteIP,
			ICECandidateType: combinedCandidateType(st),
		}
		if recvAt.IsZero() {
			rec.Error = "audio pulse timed out"
		} else {
			rtt := msBetween(sentAt, recvAt)
			netRTT := round1(max(0.0, rtt-audioDecodeMs))
			oneWayNet := round1(netRTT / 2.0)
			rec.RoundTripMs = round1(rtt)
			rec.NetRTTEstMs = &netRTT
			rec.OneWayNetEstMs = &oneWayNet
		}
		records = append(records, rec)
	}

	// --- 2. Video RTC latency probes (VP8 640x360 dark <-> bright keyframe flips) ---
	if pair.setVideoDecode != nil {
		pair.setVideoDecode(true)
	}
	bright := false
	pair.videoSrc.SetBright(false, nil)
	time.Sleep(400 * time.Millisecond)
	drainVideo(pair.recvVideo())

	for i := 0; i < cfg.RTC.Probes; i++ {
		bright = !bright
		sentCh := make(chan time.Time, 1)
		pair.videoSrc.SetBright(bright, func(_ bool, t time.Time) {
			sentCh <- t
		})

		videoDec := round1(videoDecodeMs)
		var sentAt time.Time
		select {
		case sentAt = <-sentCh:
		case <-time.After(1 * time.Second):
			st := pair.stats()
			records = append(records, RTCRecord{
				Timestamp:        time.Now().UTC().Format(time.RFC3339Nano),
				Region:           region,
				Framework:        fw,
				Media:            "video",
				Index:            i,
				Warmup:           i < cfg.RTC.Warmup,
				JoinMs:           round1(pair.joinMs),
				SubscribeMs:      round1(pair.subMs),
				JoinSubscribeMs:  round1(pair.joinMs + pair.subMs),
				LocalDecodeMs:    &videoDec,
				ICERTTMs:         round1(st.ICERTTMs),
				SFURemoteIP:      st.RemoteIP,
				ICECandidateType: combinedCandidateType(st),
				Error:            "video keyframe send hook timed out",
			})
			time.Sleep(interval)
			drainVideo(pair.recvVideo())
			continue
		}

		deadline := time.NewTimer(probeTimeout)
		var recvAt time.Time
		for recvAt.IsZero() {
			select {
			case vf, ok := <-pair.recvVideo():
				if !ok {
					goto videoDone
				}
				if vf.ReceivedAt.Before(sentAt) {
					continue
				}
				isBright := vf.Luma >= cfg.RTC.VideoLumaThreshold
				if isBright == bright {
					recvAt = vf.ReceivedAt
				}
			case <-deadline.C:
				goto videoDone
			}
		}
	videoDone:
		deadline.Stop()

		st := pair.stats()
		rec := RTCRecord{
			Timestamp:        time.Now().UTC().Format(time.RFC3339Nano),
			Region:           region,
			Framework:        fw,
			Media:            "video",
			Index:            i,
			Warmup:           i < cfg.RTC.Warmup,
			JoinMs:           round1(pair.joinMs),
			SubscribeMs:      round1(pair.subMs),
			JoinSubscribeMs:  round1(pair.joinMs + pair.subMs),
			LocalDecodeMs:    &videoDec,
			ICERTTMs:         round1(st.ICERTTMs),
			SFURemoteIP:      st.RemoteIP,
			ICECandidateType: combinedCandidateType(st),
		}
		if recvAt.IsZero() {
			rec.Error = "video keyframe flip timed out"
		} else if subKeyAt := pair.videoSrc.SubsequentKeyAfter(sentAt); !subKeyAt.IsZero() && !recvAt.Before(subKeyAt) {
			rec.Error = "video flip keyframe lost (superseded by PLI/GOP keyframe)"
		} else {
			rtt := msBetween(sentAt, recvAt)
			netRTT := round1(max(0.0, rtt-videoDecodeMs))
			oneWayNet := round1(netRTT / 2.0)
			rec.RoundTripMs = round1(rtt)
			rec.NetRTTEstMs = &netRTT
			rec.OneWayNetEstMs = &oneWayNet
		}
		records = append(records, rec)
		time.Sleep(interval)
		drainVideo(pair.recvVideo())
	}

	return records, nil
}

func drainVideo(ch <-chan videoFrame) {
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
