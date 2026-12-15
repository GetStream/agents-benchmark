//go:build !livekit

package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"slices"
	"sync"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	rtc "github.com/GetStream/getstream-go-webrtc"
	rtclogger "github.com/GetStream/getstream-go-webrtc/logger"
	sdktrack "github.com/GetStream/getstream-go-webrtc/track"
	sfu_events "github.com/GetStream/protocol/protobuf/video/sfu/event"
	sfu_models "github.com/GetStream/protocol/protobuf/video/sfu/models"
	"github.com/GetStream/protocol/protobuf/video/sfu/signal_rpc"
	"github.com/google/uuid"
	"github.com/pion/webrtc/v4"
	"github.com/sirupsen/logrus"
)

const (
	streamAgentName = "kitebase-voice"
	streamCustomer  = "voicebench"
)

// streamSetup syncs agents/stream/agent to the Stream router so sessions can reference kitebase-voice.
func streamSetup(args []string) error {
	flags := flag.NewFlagSet("stream-setup", flag.ExitOnError)
	router := flags.String("router", "http://localhost:8080", "router URL")
	dir := flags.String("agent", "agents/stream/agent", "agent directory")
	_ = flags.Parse(args)

	agent, err := agents.New(agents.Options{
		Name: streamAgentName,
		Dir:  *dir,
		LLM:  stream.Accelerated(stream.Config{Agent: streamAgentName, Backend: stream.Backend{URL: *router, CustomerID: streamCustomer}}),
	})
	if err != nil {
		return err
	}
	stored, err := agent.Sync(context.Background())
	if err != nil {
		return err
	}
	fmt.Printf("synced %s (config %s)\n", streamAgentName, stored.Id)
	return nil
}

// streamCallPeer connects one participant to a Stream Video call with optional audio and video publishing.
type streamCallPeer struct {
	userID   string
	client   *rtc.Client
	call     *rtc.Call
	speaker  *opusSpeaker
	inbound  *opusInbound
	videoSrc *videoSource
	videoIn  *videoInbound

	mu         sync.Mutex
	subscribed []*signal_rpc.TrackSubscriptionDetails
	unregister func()
	closed     bool

	remoteAudio     chan struct{}
	remoteAudioOnce sync.Once
	remoteVideo     chan struct{}
	remoteVideoOnce sync.Once
}

type streamJoinOpts struct {
	CallType     string
	CallID       string
	UserID       string
	APIKey       string
	APISecret    string
	PublishAudio bool
	PublishVideo bool
	VideoFPS     int
}

func joinStreamCall(ctx context.Context, opts streamJoinOpts) (*streamCallPeer, error) {
	if opts.APIKey == "" {
		opts.APIKey = os.Getenv("STREAM_API_KEY")
	}
	if opts.APISecret == "" {
		opts.APISecret = os.Getenv("STREAM_API_SECRET")
	}
	if opts.APIKey == "" || opts.APISecret == "" {
		return nil, errors.New("STREAM_API_KEY and STREAM_API_SECRET are required")
	}
	if opts.CallType == "" {
		opts.CallType = "default"
	}

	p := &streamCallPeer{
		userID:      opts.UserID,
		speaker:     newOpusSpeaker(),
		inbound:     newOpusInbound(),
		videoIn:     newVideoInbound(),
		remoteAudio: make(chan struct{}),
		remoteVideo: make(chan struct{}),
	}
	if opts.PublishVideo {
		p.videoSrc = newVideoSource(opts.VideoFPS)
	}

	user := rtc.User{ID: opts.UserID, Name: opts.UserID}
	clientOpts := []rtc.ClientOption{rtc.WithUser(user)}
	if os.Getenv("VOICEBENCH_DEBUG") != "" {
		l := logrus.New()
		l.SetLevel(logrus.DebugLevel)
		clientOpts = append(clientOpts, rtc.WithLogger(rtclogger.FromLogrus(l)))
	}
	client, err := rtc.NewRTCClient(opts.APIKey, opts.APISecret, clientOpts...)
	if err != nil {
		return nil, fmt.Errorf("streamrtc client: %w", err)
	}
	p.client = client
	p.call = client.Call(opts.CallType, opts.CallID)

	joinOpts := []rtc.JoinOption{
		rtc.WithJoinFlow(rtc.JoinFlowFast),
		rtc.WithAudioReceiveSlots(2),
		rtc.WithOnTrack(rtc.SubscriberFunc(func(remote rtc.OnTrackReceived) {
			p.onRemoteTrack(remote)
		})),
	}

	if opts.PublishAudio {
		info := &sfu_models.TrackInfo{
			TrackId:   uuid.NewString(),
			TrackType: sfu_models.TrackType_TRACK_TYPE_AUDIO,
		}
		audioTrack, err := sdktrack.NewAudioTrack(info, p.speaker, webrtc.RTPCodecCapability{
			MimeType:  webrtc.MimeTypeOpus,
			ClockRate: sampleRate,
			Channels:  2,
		})
		if err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("streamrtc build audio track: %w", err)
		}
		joinOpts = append(joinOpts, rtc.WithTrack(info, audioTrack))
	}

	if opts.PublishVideo {
		fps := opts.VideoFPS
		if fps <= 0 {
			fps = 30
		}
		info := &sfu_models.TrackInfo{
			TrackId:   uuid.NewString(),
			TrackType: sfu_models.TrackType_TRACK_TYPE_VIDEO,
			Layers: []*sfu_models.VideoLayer{
				{
					Rid:            "f",
					Fps:            uint32(fps),
					Bitrate:        500_000,
					VideoDimension: &sfu_models.VideoDimension{Width: 640, Height: 360},
				},
			},
		}
		vidTrack, err := sdktrack.NewVideoTrack(info, p.videoSrc, webrtc.RTPCodecCapability{
			MimeType:  webrtc.MimeTypeVP8,
			ClockRate: 90_000,
		})
		if err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("streamrtc build video track: %w", err)
		}
		joinOpts = append(joinOpts, rtc.WithTrack(info, vidTrack))
	}

	joined, err := p.call.Join(ctx, joinOpts...)
	if err != nil {
		client.Close()
		return nil, fmt.Errorf("streamrtc join %s:%s: %w", opts.CallType, opts.CallID, err)
	}

	p.watchTracks()
	p.mu.Lock()
	p.subscribed = streamVideoSubs(joined.GetCallState(), opts.UserID)
	initialSubs := slices.Clone(p.subscribed)
	p.mu.Unlock()
	if os.Getenv("VOICEBENCH_DEBUG") != "" {
		fmt.Fprintf(os.Stderr, "streamrtc[%s]: joined %s:%s flow=%s initialVideoSubs=%d participants=%d\n",
			opts.UserID, opts.CallType, opts.CallID, p.call.JoinFlow(), len(initialSubs), len(joined.GetCallState().GetParticipants()))
	}
	// Audio is auto-subscribed by the SFU on both fast and legacy join, and FastJoin
	// pre-subscribes initial video tracks. Only subscribe initial video on legacy fallback.
	if len(initialSubs) > 0 && p.call.JoinFlow() != rtc.JoinFlowFast {
		if err := p.call.SubscribeToTracks(ctx, initialSubs...); err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("streamrtc subscribe: %w", err)
		}
	}

	return p, nil
}

func (p *streamCallPeer) onRemoteTrack(remote rtc.OnTrackReceived) {
	if os.Getenv("VOICEBENCH_DEBUG") != "" {
		fmt.Fprintf(os.Stderr, "streamrtc[%s]: onRemoteTrack from=%s type=%v codec=%s\n",
			p.userID, remote.ParticipantID.UserID, remote.TrackType, remote.Track.Codec().MimeType)
	}
	if string(remote.ParticipantID.UserID) == p.userID {
		return
	}
	switch remote.TrackType {
	case sfu_models.TrackType_TRACK_TYPE_AUDIO:
		if err := p.inbound.Attach(remote.Track); err != nil {
			fmt.Fprintf(os.Stderr, "streamrtc: attach audio track: %v\n", err)
			return
		}
		p.remoteAudioOnce.Do(func() { close(p.remoteAudio) })
	case sfu_models.TrackType_TRACK_TYPE_VIDEO:
		p.videoIn.Attach(remote.Track)
		p.remoteVideoOnce.Do(func() { close(p.remoteVideo) })
	}
}

func (p *streamCallPeer) watchTracks() {
	unreg := rtc.HandleCallEvent(p.call, func(ev *sfu_events.SfuEvent_TrackPublished) {
		pub := ev.TrackPublished
		if os.Getenv("VOICEBENCH_DEBUG") != "" {
			fmt.Fprintf(os.Stderr, "streamrtc[%s]: TrackPublished from=%s session=%s type=%v\n",
				p.userID, pub.GetUserId(), pub.GetSessionId(), pub.GetType())
		}
		if pub.GetUserId() == p.userID {
			return
		}
		// Audio is auto-subscribed by the SFU; only video needs explicit subscription.
		if pub.GetType() != sfu_models.TrackType_TRACK_TYPE_VIDEO {
			return
		}
		p.mu.Lock()
		if p.closed {
			p.mu.Unlock()
			return
		}
		p.subscribed = append(p.subscribed, &signal_rpc.TrackSubscriptionDetails{
			UserId:    pub.GetUserId(),
			SessionId: pub.GetSessionId(),
			TrackType: pub.GetType(),
			Dimension: streamDefaultDimension(pub.GetType()),
		})
		subs := slices.Clone(p.subscribed)
		p.mu.Unlock()
		subCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		if err := p.call.SubscribeToTracks(subCtx, subs...); err != nil {
			fmt.Fprintf(os.Stderr, "streamrtc: resubscribe: %v\n", err)
		}
	})
	p.mu.Lock()
	p.unregister = unreg
	p.mu.Unlock()
}

func streamDefaultDimension(tt sfu_models.TrackType) *sfu_models.VideoDimension {
	if tt == sfu_models.TrackType_TRACK_TYPE_VIDEO || tt == sfu_models.TrackType_TRACK_TYPE_SCREEN_SHARE {
		return &sfu_models.VideoDimension{Width: 640, Height: 360}
	}
	return nil
}

func streamVideoSubs(state *sfu_models.CallState, selfID string) []*signal_rpc.TrackSubscriptionDetails {
	var subs []*signal_rpc.TrackSubscriptionDetails
	for _, part := range state.GetParticipants() {
		if part.GetUserId() == selfID {
			continue
		}
		for _, tt := range part.GetPublishedTracks() {
			if tt != sfu_models.TrackType_TRACK_TYPE_VIDEO {
				continue
			}
			subs = append(subs, &signal_rpc.TrackSubscriptionDetails{
				UserId:    part.GetUserId(),
				SessionId: part.GetSessionId(),
				TrackType: tt,
				Dimension: streamDefaultDimension(tt),
			})
		}
	}
	return subs
}

func (p *streamCallPeer) WaitForAgent(ctx context.Context) error {
	select {
	case <-p.remoteAudio:
		return nil
	case <-ctx.Done():
		return fmt.Errorf("streamrtc: timed out waiting for remote audio track: %w", ctx.Err())
	}
}

func (p *streamCallPeer) WaitForVideo(ctx context.Context) error {
	select {
	case <-p.remoteVideo:
		return nil
	case <-ctx.Done():
		return fmt.Errorf("streamrtc: timed out waiting for remote video track: %w", ctx.Err())
	}
}

func (p *streamCallPeer) SendPCM(pcm []int16) error      { return p.speaker.WritePCM(pcm) }
func (p *streamCallPeer) RecvAudio() <-chan audioFrame   { return p.inbound.Recv() }
func (p *streamCallPeer) RecvVideo() <-chan videoFrame   { return p.videoIn.Recv() }
func (p *streamCallPeer) Dropped() int                   { return p.inbound.Dropped() }
func (p *streamCallPeer) VideoSource() *videoSource      { return p.videoSrc }
func (p *streamCallPeer) Stats() rtcStats {
	return extractICEStats(p.call.PublisherPC(), p.call.SubscriberPC())
}

func (p *streamCallPeer) Close() error {
	p.mu.Lock()
	if p.closed {
		p.mu.Unlock()
		return nil
	}
	p.closed = true
	unreg := p.unregister
	p.mu.Unlock()

	if unreg != nil {
		unreg()
	}
	var errs []error
	if err := p.inbound.Close(); err != nil {
		errs = append(errs, err)
	}
	if err := p.speaker.Close(); err != nil {
		errs = append(errs, err)
	}
	if p.videoSrc != nil {
		_ = p.videoSrc.Close()
	}
	p.videoIn.Close()
	if p.call != nil {
		if err := p.call.Leave("voicebench finished"); err != nil {
			errs = append(errs, err)
		}
	}
	if p.client != nil {
		p.client.Close()
	}
	return errors.Join(errs...)
}

// streamVoiceSession wraps a Stream router voice session + Stream Video WebRTC caller leg.
type streamVoiceSession struct {
	peer    *streamCallPeer
	session *agents.Session
}

func openStreamVoiceSession(ctx context.Context, routerURL string, cfg Config, index int) (*streamVoiceSession, float64, error) {
	began := time.Now()
	agentID := fmt.Sprintf("voicebench-agent-%s", uuid.NewString()[:8])
	agent, err := agents.New(agents.Options{
		Name:   streamAgentName,
		UserID: agentID,
		LLM: stream.Accelerated(stream.Config{
			Agent:     streamAgentName,
			STT:       cfg.Pipeline.STT,
			LLM:       cfg.Pipeline.LLM,
			TTS:       cfg.Pipeline.TTS,
			Voice:     cfg.Pipeline.Voice,
			Greeting:  "",
			MaxTokens: cfg.Pipeline.MaxTokens,
			Backend:   stream.Backend{URL: routerURL, CustomerID: streamCustomer},
		}),
	})
	if err != nil {
		return nil, 0, fmt.Errorf("stream agent build: %w", err)
	}
	session, err := agent.Join(ctx, agents.SessionOptions{AgentID: agentID})
	if err != nil {
		return nil, msSince(began), fmt.Errorf("stream session join: %w", err)
	}
	// Drain session events so the router's event socket never back-pressures.
	go func() {
		for range session.Events() {
		}
	}()

	call := session.Call()
	peer, err := joinStreamCall(ctx, streamJoinOpts{
		CallType:     call.Type,
		CallID:       call.ID,
		UserID:       fmt.Sprintf("voicebench-caller-%d-%s", index, uuid.NewString()[:6]),
		PublishAudio: true,
	})
	if err != nil {
		_ = session.Close(context.WithoutCancel(ctx))
		return nil, msSince(began), err
	}
	if err := peer.WaitForAgent(ctx); err != nil {
		_ = peer.Close()
		_ = session.Close(context.WithoutCancel(ctx))
		return nil, msSince(began), err
	}
	return &streamVoiceSession{peer: peer, session: session}, msSince(began), nil
}

func (s *streamVoiceSession) WaitForAgent(ctx context.Context) error { return s.peer.WaitForAgent(ctx) }
func (s *streamVoiceSession) SendPCM(pcm []int16) error              { return s.peer.SendPCM(pcm) }
func (s *streamVoiceSession) RecvAudio() <-chan audioFrame           { return s.peer.RecvAudio() }
func (s *streamVoiceSession) Dropped() int                           { return s.peer.Dropped() }
func (s *streamVoiceSession) Stats() rtcStats                        { return s.peer.Stats() }
func (s *streamVoiceSession) Close() error {
	err1 := s.peer.Close()
	err2 := s.session.Close(context.Background())
	return errors.Join(err1, err2)
}

func openStreamRTCProbePair(ctx context.Context, cfg Config) (*rtcProbePair, error) {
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
}
