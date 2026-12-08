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

	"github.com/google/uuid"
	"github.com/livekit/protocol/livekit"
	lksdk "github.com/livekit/server-sdk-go/v2"
)

// RTCRecord is one audio or video RTC media-plane probe (sender -> Cloud SFU -> receiver
// on the same client host, zero clock skew).
type RTCRecord struct {
	Timestamp       string  `json:"timestamp"`
	Region          string  `json:"region"`
	Framework       string  `json:"framework"`
	Media           string  `json:"media"` // "audio" or "video"
	Index           int     `json:"index"`
	Warmup          bool    `json:"warmup"`
	JoinMs          float64 `json:"join_ms,omitempty"`
	SubscribeMs     float64 `json:"subscribe_ms,omitempty"`
	RoundTripMs     float64 `json:"round_trip_ms"`
	OneWayEstMs     float64 `json:"one_way_est_ms"`
	ICERTTMs        float64 `json:"ice_rtt_ms,omitempty"`
	SFURemoteIP     string  `json:"sfu_remote_ip,omitempty"`
	Error           string  `json:"error,omitempty"`
}

func runRTC(args []string) error {
	flags := flag.NewFlagSet("rtc", flag.ExitOnError)
	cfgPath := flags.String("config", "config.yaml", "config.yaml")
	region := flags.String("region", "local", "client region label")
	only := flags.String("only", "", "comma-separated subset of frameworks: stream,livekit")
	probesFlag := flags.Int("probes", 0, "override rtc.probes from config.yaml")
	outPath := flags.String("out", "rtc.jsonl", "output JSONL file")
	_ = flags.Parse(args)

	cfg, err := loadConfig(*cfgPath)
	if err != nil {
		return err
	}
	if *probesFlag > 0 {
		cfg.RTC.Probes = *probesFlag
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

	if err := os.MkdirAll(filepath.Dir(*outPath), 0o755); err != nil && filepath.Dir(*outPath) != "." {
		return err
	}
	outFile, err := os.Create(*outPath)
	if err != nil {
		return err
	}
	defer outFile.Close()
	enc := json.NewEncoder(outFile)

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
			_ = enc.Encode(rec)
			fmt.Printf("[%s] %s RTC ERROR: %v\n", *region, fw, err)
			continue
		}
		for _, r := range recs {
			if err := enc.Encode(r); err != nil {
				return err
			}
		}
		_ = outFile.Sync()
	}
	return nil
}

type rtcProbePair struct {
	sendAudioHook func(pcm []int16, onSend func(time.Time)) error
	recvAudio     func() <-chan audioFrame
	videoSrc      *videoSource
	recvVideo     func() <-chan videoFrame
	stats         func() rtcStats
	joinMs        float64
	subMs         float64
	closeFn       func()
}

func openRTCProbePair(ctx context.Context, fw string, cfg Config) (*rtcProbePair, error) {
	switch fw {
	case "stream":
		callID := "voicebench-rtc-" + uuid.NewString()[:8]
		began := time.Now()
		sender, err := joinStreamCall(ctx, streamJoinOpts{
			CallType:     "default",
			CallID:       callID,
			UserID:       "rtc-sender-" + uuid.NewString()[:6],
			PublishAudio: true,
			PublishVideo: true,
			VideoFPS:     cfg.RTC.VideoFPS,
		})
		if err != nil {
			return nil, fmt.Errorf("stream sender join: %w", err)
		}
		receiver, err := joinStreamCall(ctx, streamJoinOpts{
			CallType: "default",
			CallID:   callID,
			UserID:   "rtc-receiver-" + uuid.NewString()[:6],
		})
		if err != nil {
			_ = sender.Close()
			return nil, fmt.Errorf("stream receiver join: %w", err)
		}
		joinMs := msSince(began)
		subBegan := time.Now()
		if err := receiver.WaitForAgent(ctx); err != nil {
			_ = receiver.Close()
			_ = sender.Close()
			return nil, fmt.Errorf("stream wait audio track: %w", err)
		}
		if err := receiver.WaitForVideo(ctx); err != nil {
			_ = receiver.Close()
			_ = sender.Close()
			return nil, fmt.Errorf("stream wait video track: %w", err)
		}
		subMs := msSince(subBegan)
		return &rtcProbePair{
			sendAudioHook: func(pcm []int16, onSend func(time.Time)) error {
				return sender.speaker.WritePCMWithHook(pcm, onSend)
			},
			recvAudio: receiver.RecvAudio,
			videoSrc:  sender.VideoSource(),
			recvVideo: receiver.RecvVideo,
			stats:     sender.Stats,
			joinMs:    joinMs,
			subMs:     subMs,
			closeFn: func() {
				_ = receiver.Close()
				_ = sender.Close()
			},
		}, nil

	case "livekit":
		opts := livekitJoinOpts{}
		if err := resolveLiveKitCreds(&opts); err != nil {
			return nil, err
		}
		roomName := "voicebench-rtc-" + uuid.NewString()[:8]
		roomSvc := lksdk.NewRoomServiceClient(livekitHTTPURL(opts.URL), opts.APIKey, opts.APISecret)
		began := time.Now()
		if _, err := roomSvc.CreateRoom(ctx, &livekit.CreateRoomRequest{
			Name:            roomName,
			EmptyTimeout:    60,
			MaxParticipants: 4,
		}); err != nil {
			return nil, fmt.Errorf("livekit create room: %w", err)
		}
		senderOpts := opts
		senderOpts.RoomName = roomName
		senderOpts.Identity = "rtc-sender-" + uuid.NewString()[:6]
		senderOpts.PublishAudio = true
		senderOpts.PublishVideo = true
		senderOpts.VideoFPS = cfg.RTC.VideoFPS
		sender, err := joinLiveKitRoom(ctx, senderOpts)
		if err != nil {
			_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
			return nil, fmt.Errorf("livekit sender join: %w", err)
		}
		recvOpts := opts
		recvOpts.RoomName = roomName
		recvOpts.Identity = "rtc-receiver-" + uuid.NewString()[:6]
		receiver, err := joinLiveKitRoom(ctx, recvOpts)
		if err != nil {
			_ = sender.Close()
			_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
			return nil, fmt.Errorf("livekit receiver join: %w", err)
		}
		joinMs := msSince(began)
		subBegan := time.Now()
		if err := receiver.WaitForAudio(ctx); err != nil {
			_ = receiver.Close()
			_ = sender.Close()
			_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
			return nil, fmt.Errorf("livekit wait audio track: %w", err)
		}
		if err := receiver.WaitForVideo(ctx); err != nil {
			_ = receiver.Close()
			_ = sender.Close()
			_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
			return nil, fmt.Errorf("livekit wait video track: %w", err)
		}
		subMs := msSince(subBegan)
		return &rtcProbePair{
			sendAudioHook: func(pcm []int16, onSend func(time.Time)) error {
				if onSend != nil {
					onSend(time.Now())
				}
				return sender.SendPCM(pcm)
			},
			recvAudio: receiver.RecvAudio,
			videoSrc:  sender.VideoSource(),
			recvVideo: receiver.RecvVideo,
			stats:     sender.Stats,
			joinMs:    joinMs,
			subMs:     subMs,
			closeFn: func() {
				_ = receiver.Close()
				_ = sender.Close()
				dctx, dcancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer dcancel()
				_, _ = roomSvc.DeleteRoom(dctx, &livekit.DeleteRoomRequest{Room: roomName})
			},
		}, nil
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

	// --- 1. Audio RTC latency probes ---
	audioTicker := time.NewTicker(opusFrameDuration)
	defer audioTicker.Stop()
	for i := 0; i < cfg.RTC.Probes; i++ {
		// Ensure silence before injecting the pulse.
		for s := 0; s < 10; s++ {
			<-audioTicker.C
			_ = pair.sendAudioHook(silence, nil)
			drainAudio(pair.recvAudio())
		}

		sentCh := make(chan time.Time, 1)
		for p := 0; p < pulseFrames; p++ {
			<-audioTicker.C
			var hook func(time.Time)
			if p == 0 {
				hook = func(t time.Time) { sentCh <- t }
			}
			_ = pair.sendAudioHook(pulse, hook)
		}

		var sentAt time.Time
		select {
		case sentAt = <-sentCh:
		case <-time.After(500 * time.Millisecond):
			sentAt = time.Now()
		}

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
			Timestamp:   time.Now().UTC().Format(time.RFC3339Nano),
			Region:      region,
			Framework:   fw,
			Media:       "audio",
			Index:       i,
			Warmup:      i < cfg.RTC.Warmup,
			JoinMs:      round1(pair.joinMs),
			SubscribeMs: round1(pair.subMs),
			ICERTTMs:    round1(st.ICERTTMs),
			SFURemoteIP: st.RemoteIP,
		}
		if recvAt.IsZero() {
			rec.Error = "audio pulse timed out"
		} else {
			rtt := msBetween(sentAt, recvAt)
			rec.RoundTripMs = round1(rtt)
			rec.OneWayEstMs = round1(rtt / 2.0)
		}
		records = append(records, rec)
	}

	// --- 2. Video RTC latency probes (VP8 640x360 dark <-> bright keyframe flips) ---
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

		var sentAt time.Time
		select {
		case sentAt = <-sentCh:
		case <-time.After(1 * time.Second):
			sentAt = time.Now()
		}

		deadline := time.NewTimer(probeTimeout)
		var recvAt time.Time
		for recvAt.IsZero() {
			select {
			case vf, ok := <-pair.recvVideo():
				if !ok {
					break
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
			Timestamp:   time.Now().UTC().Format(time.RFC3339Nano),
			Region:      region,
			Framework:   fw,
			Media:       "video",
			Index:       i,
			Warmup:      i < cfg.RTC.Warmup,
			JoinMs:      round1(pair.joinMs),
			SubscribeMs: round1(pair.subMs),
			ICERTTMs:    round1(st.ICERTTMs),
			SFURemoteIP: st.RemoteIP,
		}
		if recvAt.IsZero() {
			rec.Error = "video keyframe flip timed out"
		} else {
			rtt := msBetween(sentAt, recvAt)
			rec.RoundTripMs = round1(rtt)
			rec.OneWayEstMs = round1(rtt / 2.0)
		}
		records = append(records, rec)
		time.Sleep(interval / 2)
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
