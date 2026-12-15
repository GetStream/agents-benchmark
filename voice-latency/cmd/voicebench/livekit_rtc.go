//go:build livekit

package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/livekit/protocol/livekit"
	lksdk "github.com/livekit/server-sdk-go/v2"
	"github.com/pion/webrtc/v4"
	webrtcmedia "github.com/pion/webrtc/v4/pkg/media"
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
	stopVideo       chan struct{}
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

	room, err := lksdk.ConnectToRoom(opts.URL, lksdk.ConnectInfo{
		APIKey:              opts.APIKey,
		APISecret:           opts.APISecret,
		RoomName:            opts.RoomName,
		ParticipantIdentity: opts.Identity,
	}, cb, lksdk.WithAutoSubscribe(true))
	if err != nil {
		return nil, fmt.Errorf("livekit connect %s: %w", opts.RoomName, err)
	}
	p.room = room

	// Check if an agent participant was already in the room before our callback fired.
	for _, rp := range room.GetRemoteParticipants() {
		if rp.Kind() == lksdk.ParticipantAgent || strings.Contains(rp.Identity(), "agent") {
			p.agentJoinedOnce.Do(func() { close(p.agentJoined) })
		}
	}

	if opts.PublishAudio {
		at, err := lksdk.NewLocalSampleTrack(webrtc.RTPCodecCapability{
			MimeType:  webrtc.MimeTypeOpus,
			ClockRate: sampleRate,
			Channels:  2,
		})
		if err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("livekit audio track: %w", err)
		}
		if _, err := room.LocalParticipant.PublishTrack(at, &lksdk.TrackPublicationOptions{
			Name:   "microphone",
			Source: livekit.TrackSource_MICROPHONE,
		}); err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("livekit publish audio: %w", err)
		}
		p.audioTrack = at
	}

	if opts.PublishVideo {
		vt, err := lksdk.NewLocalSampleTrack(webrtc.RTPCodecCapability{
			MimeType:  webrtc.MimeTypeVP8,
			ClockRate: 90_000,
		})
		if err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("livekit video track: %w", err)
		}
		if _, err := room.LocalParticipant.PublishTrack(vt, &lksdk.TrackPublicationOptions{
			Name:        "camera",
			Source:      livekit.TrackSource_CAMERA,
			VideoWidth:  640,
			VideoHeight: 360,
		}); err != nil {
			_ = p.Close()
			return nil, fmt.Errorf("livekit publish video: %w", err)
		}
		p.videoTrack = vt
		go p.pumpVideo(opts.VideoFPS)
	}

	return p, nil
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
	if p.audioTrack == nil {
		return errors.New("livekit: audio track not published")
	}
	pkts, err := p.speaker.EncodePackets(pcm)
	if err != nil {
		return err
	}
	for _, pkt := range pkts {
		if err := p.audioTrack.WriteSample(webrtcmedia.Sample{Data: pkt, Duration: opusFrameDuration}, nil); err != nil {
			return err
		}
	}
	return nil
}

func (p *livekitPeer) WaitForAgent(ctx context.Context) error {
	// Wait for the agent participant to join AND publish its audio track (or join if LiveKit
	// publishes audio lazily on first speech — wait up to 5s for audio track after agent joins).
	select {
	case <-p.remoteAudio:
		return nil
	case <-p.agentJoined:
		select {
		case <-p.remoteAudio:
			return nil
		case <-time.After(3 * time.Second):
			// Agent is connected in room; LiveKit may publish its audio track on first reply.
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	case <-ctx.Done():
		return fmt.Errorf("livekit: timed out waiting for agent: %w", ctx.Err())
	}
}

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
	// LiveKit server-sdk-go exposes PeerConnection stats via room's Engine if accessible,
	// or we collect publisher/subscriber stats via room.GetStats() if available.
	return rtcStats{}
}

func (p *livekitPeer) Close() error {
	p.mu.Lock()
	if p.closed {
		p.mu.Unlock()
		return nil
	}
	p.closed = true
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

func openLiveKitVoiceSession(ctx context.Context, index int) (*livekitVoiceSession, float64, error) {
	began := time.Now()
	opts := livekitJoinOpts{}
	if err := resolveLiveKitCreds(&opts); err != nil {
		return nil, 0, err
	}
	roomName := fmt.Sprintf("voicebench-%d-%s", index, uuid.NewString()[:8])
	httpURL := livekitHTTPURL(opts.URL)

	roomSvc := lksdk.NewRoomServiceClient(httpURL, opts.APIKey, opts.APISecret)
	if _, err := roomSvc.CreateRoom(ctx, &livekit.CreateRoomRequest{
		Name:            roomName,
		EmptyTimeout:    60,
		MaxParticipants: 4,
	}); err != nil {
		return nil, msSince(began), fmt.Errorf("livekit create room: %w", err)
	}

	dispatchSvc := lksdk.NewAgentDispatchServiceClient(httpURL, opts.APIKey, opts.APISecret)
	if _, err := dispatchSvc.CreateDispatch(ctx, &livekit.CreateAgentDispatchRequest{
		AgentName: livekitAgentName,
		Room:      roomName,
	}); err != nil {
		_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
		return nil, msSince(began), fmt.Errorf("livekit dispatch agent: %w", err)
	}

	opts.RoomName = roomName
	opts.Identity = fmt.Sprintf("voicebench-caller-%d", index)
	opts.PublishAudio = true
	peer, err := joinLiveKitRoom(ctx, opts)
	if err != nil {
		_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
		return nil, msSince(began), err
	}
	if err := peer.WaitForAgent(ctx); err != nil {
		_ = peer.Close()
		_, _ = roomSvc.DeleteRoom(context.Background(), &livekit.DeleteRoomRequest{Room: roomName})
		return nil, msSince(began), err
	}
	return &livekitVoiceSession{peer: peer, roomName: roomName, roomSvc: roomSvc}, msSince(began), nil
}

func (s *livekitVoiceSession) WaitForAgent(ctx context.Context) error { return s.peer.WaitForAgent(ctx) }
func (s *livekitVoiceSession) SendPCM(pcm []int16) error              { return s.peer.SendPCM(pcm) }
func (s *livekitVoiceSession) RecvAudio() <-chan audioFrame           { return s.peer.RecvAudio() }
func (s *livekitVoiceSession) Dropped() int                           { return s.peer.Dropped() }
func (s *livekitVoiceSession) Stats() rtcStats                        { return s.peer.Stats() }
func (s *livekitVoiceSession) Close() error {
	err := s.peer.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, _ = s.roomSvc.DeleteRoom(ctx, &livekit.DeleteRoomRequest{Room: s.roomName})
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
}
