//go:build livekit

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/livekit/protocol/auth"
	"github.com/livekit/protocol/livekit"
	lksdk "github.com/livekit/server-sdk-go/v2"
	"github.com/pion/rtcp"
	"github.com/pion/webrtc/v4"
)

const livekitAgentName = "kitebase-voice"

// livekitPeer connects one participant to a LiveKit Cloud room with optional audio & video tracks.
type livekitPeer struct {
	room       *lksdk.Room
	speaker    *opusSpeaker
	audioTrack *lksdk.LocalTrack
	inbound    *opusInbound
	videoTrack *lksdk.LocalTrack
	videoSrc   *videoSource
	videoIn    *videoInbound

	mu              sync.Mutex
	closed          bool
	stopAudio       chan struct{}
	stopVideo       chan struct{}
	usedFallback    atomic.Bool
	remoteAudio     chan struct{}
	remoteAudioOnce sync.Once
	remoteVideo     chan struct{}
	remoteVideoOnce sync.Once
	agentJoined     chan struct{}
	agentJoinedOnce sync.Once
}

type livekitJoinOpts struct {
	URL          string
	APIKey       string
	APISecret    string
	RoomName     string
	Identity     string
	PublishAudio bool
	PublishVideo bool
	VideoFPS     int
	RoomConfig   *livekit.RoomConfiguration
}

func resolveLiveKitCreds(opts *livekitJoinOpts) error {
	if opts.URL == "" {
		opts.URL = os.Getenv("LIVEKIT_URL")
	}
	if opts.APIKey == "" {
		opts.APIKey = os.Getenv("LIVEKIT_API_KEY")
	}
	if opts.APISecret == "" {
		opts.APISecret = os.Getenv("LIVEKIT_API_SECRET")
	}
	if opts.URL == "" || opts.APIKey == "" || opts.APISecret == "" {
		return errors.New("LIVEKIT_URL, LIVEKIT_API_KEY, and LIVEKIT_API_SECRET are required")
	}
	return nil
}

func livekitHTTPURL(wsURL string) string {
	u := strings.Replace(wsURL, "wss://", "https://", 1)
	return strings.Replace(u, "ws://", "http://", 1)
}

func joinLiveKitRoom(ctx context.Context, opts livekitJoinOpts) (*livekitPeer, error) {
	if err := resolveLiveKitCreds(&opts); err != nil {
		return nil, err
	}

	p := &livekitPeer{
		speaker:     newOpusSpeaker(),
		inbound:     newOpusInbound(),
		videoIn:     newVideoInbound(),
		stopAudio:   make(chan struct{}),
		stopVideo:   make(chan struct{}),
		remoteAudio: make(chan struct{}),
		remoteVideo: make(chan struct{}),
		agentJoined: make(chan struct{}),
	}
	if opts.PublishVideo {
		p.videoSrc = newVideoSource(opts.VideoFPS)
	}

	cb := &lksdk.RoomCallback{
		OnParticipantConnected: func(rp *lksdk.RemoteParticipant) {
			if rp.Kind() == lksdk.ParticipantAgent || strings.Contains(rp.Identity(), "agent") {
				p.agentJoinedOnce.Do(func() { close(p.agentJoined) })
			}
		},
		ParticipantCallback: lksdk.ParticipantCallback{
			OnTrackSubscribed: func(track *webrtc.TrackRemote, pub *lksdk.RemoteTrackPublication, rp *lksdk.RemoteParticipant) {
				if rp.Identity() == opts.Identity {
					return
				}
				switch track.Kind() {
				case webrtc.RTPCodecTypeAudio:
					if err := p.inbound.Attach(track); err == nil {
						p.remoteAudioOnce.Do(func() { close(p.remoteAudio) })
					}
				case webrtc.RTPCodecTypeVideo:
					p.videoIn.Attach(track)
					p.remoteVideoOnce.Do(func() { close(p.remoteVideo) })
				}
			},
		},
	}

	at := auth.NewAccessToken(opts.APIKey, opts.APISecret).
		SetIdentity(opts.Identity).
		SetVideoGrant(&auth.VideoGrant{
			RoomJoin: true,
			Room:     opts.RoomName,
		}).
		SetValidFor(time.Hour)
	if opts.RoomConfig != nil {
		at.SetRoomConfig(opts.RoomConfig)
	}
	token, err := at.ToJWT()
	if err != nil {
		return nil, fmt.Errorf("livekit sign token %s: %w", opts.RoomName, err)
	}

	room := lksdk.NewRoom(cb)
	if err := room.JoinWithContextAndToken(ctx, opts.URL, token, lksdk.WithAutoSubscribe(true)); err != nil {
		return nil, fmt.Errorf("livekit connect %s: %w", opts.RoomName, err)
	}
	p.room = room

	// Check if an agent participant was already in the room before our callback fired.
	for _, rp := range room.GetRemoteParticipants() {
		if rp.Kind() == lksdk.ParticipantAgent || strings.Contains(rp.Identity(), "agent") {
			p.agentJoinedOnce.Do(func() { close(p.agentJoined) })
		}
	}

	// Publish audio and video concurrently when both are requested so two sequential
	// renegotiation round trips do not penalize setup time.
	var pubWG sync.WaitGroup
	var pubMu sync.Mutex
	var pubErrs []error
	recordPubErr := func(err error) {
		pubMu.Lock()
		pubErrs = append(pubErrs, err)
		pubMu.Unlock()
	}

	if opts.PublishAudio {
		pubWG.Add(1)
		go func() {
			defer pubWG.Done()
			at, err := lksdk.NewLocalSampleTrack(webrtc.RTPCodecCapability{
				MimeType:  webrtc.MimeTypeOpus,
				ClockRate: sampleRate,
				Channels:  2,
			})
			if err != nil {
				recordPubErr(fmt.Errorf("livekit audio track: %w", err))
				return
			}
			if _, err := room.LocalParticipant.PublishTrack(at, &lksdk.TrackPublicationOptions{
				Name:   "microphone",
				Source: livekit.TrackSource_MICROPHONE,
			}); err != nil {
				recordPubErr(fmt.Errorf("livekit publish audio: %w", err))
				return
			}
			pubMu.Lock()
			p.audioTrack = at
			pubMu.Unlock()
			// Pump continuous 20 ms silence/encoded audio immediately so Pion delivers
			// OnTrack on the receiver without waiting for the first probe packet.
			go p.pumpAudio()
		}()
	}

	if opts.PublishVideo {
		pubWG.Add(1)
		go func() {
			defer pubWG.Done()
			vt, err := lksdk.NewLocalSampleTrack(webrtc.RTPCodecCapability{
				MimeType:  webrtc.MimeTypeVP8,
				ClockRate: 90_000,
			}, lksdk.WithRTCPHandler(func(pkt rtcp.Packet) {
				switch pkt.(type) {
				case *rtcp.PictureLossIndication, *rtcp.FullIntraRequest:
					_ = p.videoSrc.ForceKeyFrame()
				}
			}))
			if err != nil {
				recordPubErr(fmt.Errorf("livekit video track: %w", err))
				return
			}
			if _, err := room.LocalParticipant.PublishTrack(vt, &lksdk.TrackPublicationOptions{
				Name:        "camera",
				Source:      livekit.TrackSource_CAMERA,
				VideoWidth:  1280,
				VideoHeight: 720,
			}); err != nil {
				recordPubErr(fmt.Errorf("livekit publish video: %w", err))
				return
			}
			pubMu.Lock()
			p.videoTrack = vt
			pubMu.Unlock()
			go p.pumpVideo(opts.VideoFPS)
		}()
	}

	pubDone := make(chan struct{})
	go func() {
		pubWG.Wait()
		close(pubDone)
	}()
	select {
	case <-pubDone:
	case <-ctx.Done():
		_ = p.Close()
		return nil, fmt.Errorf("livekit publish %s: %w", opts.RoomName, ctx.Err())
	}
	if len(pubErrs) > 0 {
		_ = p.Close()
		return nil, errors.Join(pubErrs...)
	}

	return p, nil
}

func (p *livekitPeer) pumpAudio() {
	ticker := time.NewTicker(opusFrameDuration)
	defer ticker.Stop()
	for {
		select {
		case <-p.stopAudio:
			return
		case <-ticker.C:
			sample, err := p.speaker.NextSample(context.Background())
			if err != nil {
				return
			}
			_ = p.audioTrack.WriteSample(sample, nil)
		}
	}
}

func (p *livekitPeer) pumpVideo(fps int) {
	if fps <= 0 {
		fps = 30
	}
	ticker := time.NewTicker(time.Second / time.Duration(fps))
	defer ticker.Stop()
	for {
		select {
		case <-p.stopVideo:
			return
		case <-ticker.C:
			sample, err := p.videoSrc.NextSample(context.Background())
			if err != nil {
				return
			}
			_ = p.videoTrack.WriteSample(sample, nil)
		}
	}
}

func (p *livekitPeer) SendPCM(pcm []int16) error {
	return p.SendPCMWithHook(pcm, nil)
}

// SendPCMWithHook queues encoded Opus frames for the continuous audio pump, invoking
// onSend at the exact moment the first packet is pulled — matching Stream's boundary.
func (p *livekitPeer) SendPCMWithHook(pcm []int16, onSend func(time.Time)) error {
	p.mu.Lock()
	hasTrack := p.audioTrack != nil
	p.mu.Unlock()
	if !hasTrack {
		return errors.New("livekit: audio track not published")
	}
	return p.speaker.WritePCMWithHook(pcm, onSend)
}

func (p *livekitPeer) WaitForAgent(ctx context.Context) error {
	// Wait for the agent participant to join AND publish its audio track (or fall back
	// after 3s if LiveKit publishes audio lazily on first speech).
	select {
	case <-p.remoteAudio:
		return nil
	case <-p.agentJoined:
		select {
		case <-p.remoteAudio:
			return nil
		case <-time.After(3 * time.Second):
			p.usedFallback.Store(true)
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	case <-ctx.Done():
		return fmt.Errorf("livekit: timed out waiting for agent: %w", ctx.Err())
	}
}

func (p *livekitPeer) ReadinessFallback() bool { return p.usedFallback.Load() }

func (p *livekitPeer) WaitForAudio(ctx context.Context) error {
	select {
	case <-p.remoteAudio:
		return nil
	case <-ctx.Done():
		return fmt.Errorf("livekit: timed out waiting for remote audio track: %w", ctx.Err())
	}
}

func (p *livekitPeer) WaitForVideo(ctx context.Context) error {
	select {
	case <-p.remoteVideo:
		return nil
	case <-ctx.Done():
		return fmt.Errorf("livekit: timed out waiting for remote video track: %w", ctx.Err())
	}
}

func (p *livekitPeer) RecvAudio() <-chan audioFrame { return p.inbound.Recv() }
func (p *livekitPeer) RecvVideo() <-chan videoFrame { return p.videoIn.Recv() }
func (p *livekitPeer) Dropped() int                 { return p.inbound.Dropped() }
func (p *livekitPeer) VideoSource() *videoSource    { return p.videoSrc }

func (p *livekitPeer) Stats() rtcStats {
	if p.room == nil || p.room.LocalParticipant == nil {
		return rtcStats{}
	}
	return extractICEStats(
		p.room.LocalParticipant.GetPublisherPeerConnection(),
		p.room.LocalParticipant.GetSubscriberPeerConnection(),
	)
}

func (p *livekitPeer) Close() error {
	p.mu.Lock()
	if p.closed {
		p.mu.Unlock()
		return nil
	}
	p.closed = true
	close(p.stopAudio)
	close(p.stopVideo)
	p.mu.Unlock()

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
	if p.room != nil {
		p.room.Disconnect()
	}
	return errors.Join(errs...)
}

// openLiveKitVoiceSession dispatches the kitebase-voice agent to a fresh LiveKit room,
// joins as the caller, and waits for the agent to be ready.
type livekitVoiceSession struct {
	peer     *livekitPeer
	roomName string
	roomSvc  *lksdk.RoomServiceClient
}

func deleteLiveKitRoom(roomSvc *lksdk.RoomServiceClient, roomName string) {
	if roomSvc == nil || roomName == "" {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, _ = roomSvc.DeleteRoom(ctx, &livekit.DeleteRoomRequest{Room: roomName})
}

func openLiveKitVoiceSession(ctx context.Context, index int) (*livekitVoiceSession, float64, float64, float64, error) {
	began := time.Now()
	opts := livekitJoinOpts{}
	if err := resolveLiveKitCreds(&opts); err != nil {
		return nil, 0, 0, 0, err
	}
	roomName := fmt.Sprintf("voicebench-%d-%s", index, uuid.NewString()[:8])
	roomSvc := lksdk.NewRoomServiceClient(livekitHTTPURL(opts.URL), opts.APIKey, opts.APISecret)

	// Mint a JWT with RoomAgentDispatch so room creation and agent dispatch happen inside
	// the WebRTC join itself, avoiding two extra serial cross-region HTTPS RPCs.
	opts.RoomName = roomName
	opts.Identity = fmt.Sprintf("voicebench-caller-%d", index)
	opts.PublishAudio = true
	opts.RoomConfig = &livekit.RoomConfiguration{
		EmptyTimeout:    60,
		MaxParticipants: 4,
		Agents: []*livekit.RoomAgentDispatch{
			{AgentName: livekitAgentName},
		},
	}
	rtcBegan := time.Now()
	peer, err := joinLiveKitRoom(ctx, opts)
	if err != nil {
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, msSince(began), 0, msSince(rtcBegan), err
	}
	if err := peer.WaitForAgent(ctx); err != nil {
		_ = peer.Close()
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, msSince(began), 0, msSince(rtcBegan), err
	}
	rtcMs := msSince(rtcBegan)
	return &livekitVoiceSession{peer: peer, roomName: roomName, roomSvc: roomSvc}, msSince(began), 0, rtcMs, nil
}

func (s *livekitVoiceSession) WaitForAgent(ctx context.Context) error { return s.peer.WaitForAgent(ctx) }
func (s *livekitVoiceSession) ReadinessFallback() bool                { return s.peer.ReadinessFallback() }
func (s *livekitVoiceSession) SendPCM(pcm []int16) error              { return s.peer.SendPCM(pcm) }
func (s *livekitVoiceSession) SendPCMWithHook(pcm []int16, onSend func(time.Time)) error {
	return s.peer.SendPCMWithHook(pcm, onSend)
}
func (s *livekitVoiceSession) RecvAudio() <-chan audioFrame { return s.peer.RecvAudio() }
func (s *livekitVoiceSession) Dropped() int                 { return s.peer.Dropped() }
func (s *livekitVoiceSession) Stats() rtcStats              { return s.peer.Stats() }
func (s *livekitVoiceSession) Close() error {
	err := s.peer.Close()
	deleteLiveKitRoom(s.roomSvc, s.roomName)
	return err
}

func openLiveKitRTCProbePair(ctx context.Context, cfg Config) (*rtcProbePair, error) {
	opts := livekitJoinOpts{}
	if err := resolveLiveKitCreds(&opts); err != nil {
		return nil, err
	}
	roomName := "voicebench-rtc-" + uuid.NewString()[:8]
	roomSvc := lksdk.NewRoomServiceClient(livekitHTTPURL(opts.URL), opts.APIKey, opts.APISecret)
	began := time.Now()
	senderOpts := opts
	senderOpts.RoomName = roomName
	senderOpts.Identity = "rtc-sender-" + uuid.NewString()[:6]
	senderOpts.PublishAudio = true
	senderOpts.PublishVideo = true
	senderOpts.VideoFPS = cfg.RTC.VideoFPS
	// LiveKit auto-creates the room on first join; pass room config in the JWT instead of
	// making a redundant cross-region CreateRoom RPC.
	senderOpts.RoomConfig = &livekit.RoomConfiguration{
		EmptyTimeout:    60,
		MaxParticipants: 4,
	}
	sender, err := joinLiveKitRoom(ctx, senderOpts)
	if err != nil {
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, fmt.Errorf("livekit sender join: %w", err)
	}
	recvOpts := opts
	recvOpts.RoomName = roomName
	recvOpts.Identity = "rtc-receiver-" + uuid.NewString()[:6]
	receiver, err := joinLiveKitRoom(ctx, recvOpts)
	if err != nil {
		_ = sender.Close()
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, fmt.Errorf("livekit receiver join: %w", err)
	}
	joinMs := msSince(began)
	subBegan := time.Now()
	if err := receiver.WaitForAudio(ctx); err != nil {
		_ = receiver.Close()
		_ = sender.Close()
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, fmt.Errorf("livekit wait audio track: %w", err)
	}
	if err := receiver.WaitForVideo(ctx); err != nil {
		_ = receiver.Close()
		_ = sender.Close()
		deleteLiveKitRoom(roomSvc, roomName)
		return nil, fmt.Errorf("livekit wait video track: %w", err)
	}
	subMs := msSince(subBegan)
	return &rtcProbePair{
		sendAudioHook:  sender.SendPCMWithHook,
		recvAudio:      receiver.RecvAudio,
		videoSrc:       sender.VideoSource(),
		recvVideo:      receiver.RecvVideo,
		setVideoDecode: receiver.videoIn.SetDecodeEnabled,
		stats:          sender.Stats,
		joinMs:         joinMs,
		subMs:          subMs,
		closeFn: func() {
			_ = receiver.Close()
			_ = sender.Close()
			deleteLiveKitRoom(roomSvc, roomName)
		},
	}, nil
}
