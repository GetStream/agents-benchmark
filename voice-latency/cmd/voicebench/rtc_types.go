package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"sync"
	"sync/atomic"
	"time"

	webrtcaudio "github.com/GetStream/getstream-go-webrtc/audio"
	"github.com/GetStream/getstream-go-webrtc/audio/opus"
	audiortc "github.com/GetStream/getstream-go-webrtc/audio/rtc"
	"github.com/pion/webrtc/v4"
	webrtcmedia "github.com/pion/webrtc/v4/pkg/media"
)

const (
	opusFrameDuration  = 20 * time.Millisecond
	playoutFrames      = 24
	audioLevelSilent   = 127
	audioLevelSpeaking = 20
)

var opusSilenceFrame = []byte{0xf8, 0xff, 0xfe}

// audioFrame is one decoded 20 ms 48 kHz mono PCM frame and the moment it arrived.
type audioFrame struct {
	PCM        []int16
	ReceivedAt time.Time
}

// rtcStats summarizes the WebRTC transport stats for a peer connection.
type rtcStats struct {
	ICERTTMs      float64
	RemoteIP      string
	CandidateType string
}

// extractICEStats reads the nominated/succeeded ICE candidate pair RTT and remote IP
// from one or more Pion PeerConnections.
func extractICEStats(pcs ...*webrtc.PeerConnection) rtcStats {
	var best rtcStats
	for _, pc := range pcs {
		if pc == nil {
			continue
		}
		report := pc.GetStats()
		remotes := map[string]webrtc.ICECandidateStats{}
		for _, stat := range report {
			if c, ok := stat.(webrtc.ICECandidateStats); ok && c.Type == webrtc.StatsTypeRemoteCandidate {
				remotes[c.ID] = c
			}
		}
		for _, stat := range report {
			pair, ok := stat.(webrtc.ICECandidatePairStats)
			if !ok {
				continue
			}
			if pair.State != webrtc.StatsICECandidatePairStateSucceeded && !pair.Nominated {
				continue
			}
			if pair.CurrentRoundTripTime > 0 || best.RemoteIP == "" {
				s := rtcStats{ICERTTMs: pair.CurrentRoundTripTime * 1000}
				if rem, ok := remotes[pair.RemoteCandidateID]; ok {
					s.RemoteIP = rem.IP
					s.CandidateType = rem.CandidateType.String()
				}
				if s.ICERTTMs > 0 {
					return s
				}
				best = s
			}
		}
	}
	return best
}

type queuedOpusFrame struct {
	data   []byte
	onSend func(time.Time)
}

// opusSpeaker encodes 48 kHz mono int16 PCM into 20 ms Opus packets and implements
// getstream-go-webrtc/track.AudioSampleProvider as well as pull-based encoding for LiveKit.
type opusSpeaker struct {
	mu       sync.Mutex
	drained  *sync.Cond
	frames   []queuedOpusFrame
	encoder  *opus.Encoder
	speaking bool
	closed   bool
}

func newOpusSpeaker() *opusSpeaker {
	s := &opusSpeaker{}
	s.drained = sync.NewCond(&s.mu)
	return s
}

func (s *opusSpeaker) EncodePackets(pcm []int16) ([][]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return nil, errors.New("speaker closed")
	}
	if s.encoder == nil {
		enc, err := opus.NewEncoder(opus.Config{SampleRate: sampleRate, FrameDuration: opusFrameDuration})
		if err != nil {
			return nil, fmt.Errorf("opus encoder: %w", err)
		}
		s.encoder = enc
	}
	return s.encoder.Encode(webrtcaudio.FromInt16(pcm, sampleRate, 1))
}

func (s *opusSpeaker) WritePCM(pcm []int16) error {
	return s.WritePCMWithHook(pcm, nil)
}

// WritePCMWithHook queues PCM and invokes onFirstSend at the exact moment the first
// encoded Opus packet of this write is pulled by the WebRTC track writer.
func (s *opusSpeaker) WritePCMWithHook(pcm []int16, onFirstSend func(time.Time)) error {
	if len(pcm) == 0 {
		return nil
	}
	pkts, err := s.EncodePackets(pcm)
	if err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return errors.New("speaker closed")
	}
	for idx, pkt := range pkts {
		var cb func(time.Time)
		if idx == 0 {
			cb = onFirstSend
		}
		s.frames = append(s.frames, queuedOpusFrame{data: pkt, onSend: cb})
	}
	for len(s.frames) > playoutFrames && !s.closed {
		s.drained.Wait()
	}
	return nil
}

func (s *opusSpeaker) NextSample(ctx context.Context) (webrtcmedia.Sample, error) {
	if err := ctx.Err(); err != nil {
		return webrtcmedia.Sample{}, err
	}
	s.mu.Lock()
	if len(s.frames) == 0 {
		s.speaking = false
		s.mu.Unlock()
		return webrtcmedia.Sample{Data: opusSilenceFrame, Duration: opusFrameDuration}, nil
	}
	qf := s.frames[0]
	s.frames = s.frames[1:]
	s.speaking = true
	s.drained.Signal()
	s.mu.Unlock()
	if qf.onSend != nil {
		qf.onSend(time.Now())
	}
	return webrtcmedia.Sample{Data: qf.data, Duration: opusFrameDuration}, nil
}

func (s *opusSpeaker) CurrentAudioLevel() uint8 {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.speaking {
		return audioLevelSpeaking
	}
	return audioLevelSilent
}

func (s *opusSpeaker) OnBind() error   { return nil }
func (s *opusSpeaker) OnUnbind() error { return nil }

func (s *opusSpeaker) Close() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return nil
	}
	s.closed = true
	s.frames = nil
	s.encoder = nil
	s.drained.Broadcast()
	return nil
}

// opusInbound decodes one or more remote Opus tracks into 20 ms 48 kHz mono PCM frames.
type opusInbound struct {
	recv chan audioFrame

	mu        sync.Mutex
	listening map[string]chan struct{}
	pending   []int16
	dropped   int
	closed    bool
}

func newOpusInbound() *opusInbound {
	return &opusInbound{
		recv:      make(chan audioFrame, 128),
		listening: map[string]chan struct{}{},
	}
}

func (i *opusInbound) Attach(track *webrtc.TrackRemote) error {
	reader, err := audiortc.NewTrackReader(track,
		audiortc.ReaderConfig{Opus: opus.Config{SampleRate: sampleRate}})
	if err != nil {
		return fmt.Errorf("decode remote audio: %w", err)
	}
	stop := make(chan struct{})
	i.mu.Lock()
	if i.closed {
		i.mu.Unlock()
		reader.Close()
		return nil
	}
	if prev, ok := i.listening[track.ID()]; ok {
		close(prev)
	}
	i.listening[track.ID()] = stop
	i.mu.Unlock()

	go func() {
		defer reader.Close()
		for pcm, err := range reader.Frames() {
			if err != nil {
				return
			}
			select {
			case <-stop:
				return
			default:
			}
			i.push(pcm.ToInt16().Int16(), time.Now())
		}
	}()
	return nil
}

func (i *opusInbound) push(samples []int16, at time.Time) {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.closed {
		return
	}
	i.pending = append(i.pending, samples...)
	for len(i.pending) >= frameSamples {
		chunk := make([]int16, frameSamples)
		copy(chunk, i.pending[:frameSamples])
		i.pending = i.pending[frameSamples:]
		select {
		case i.recv <- audioFrame{PCM: chunk, ReceivedAt: at}:
		default:
			i.dropped++
		}
	}
}

func (i *opusInbound) Recv() <-chan audioFrame { return i.recv }

func (i *opusInbound) Dropped() int {
	i.mu.Lock()
	defer i.mu.Unlock()
	return i.dropped
}

func (i *opusInbound) Close() error {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.closed {
		return nil
	}
	i.closed = true
	for _, stop := range i.listening {
		close(stop)
	}
	i.listening = nil
	close(i.recv)
	return nil
}

// videoInbound reads RTP packets from a remote VP8 track and emits decoded videoFrames.
type videoInbound struct {
	recv          chan videoFrame
	decodeEnabled atomic.Bool

	mu     sync.Mutex
	stops  []chan struct{}
	closed bool
}

func newVideoInbound() *videoInbound {
	v := &videoInbound{recv: make(chan videoFrame, 64)}
	v.decodeEnabled.Store(true)
	return v
}

// SetDecodeEnabled toggles VP8 frame reassembly/decoding while continuing to drain RTP
// packets so audio probes do not contend with pure-Go VP8 decoding on the receiver.
func (v *videoInbound) SetDecodeEnabled(enabled bool) {
	v.decodeEnabled.Store(enabled)
}

func (v *videoInbound) Attach(track *webrtc.TrackRemote) {
	stop := make(chan struct{})
	v.mu.Lock()
	if v.closed {
		v.mu.Unlock()
		return
	}
	v.stops = append(v.stops, stop)
	v.mu.Unlock()

	go func() {
		reasm := newVP8Reassembler()
		for {
			select {
			case <-stop:
				return
			default:
			}
			pkt, _, err := track.ReadRTP()
			if err != nil {
				if errors.Is(err, io.EOF) {
					return
				}
				return
			}
			if !v.decodeEnabled.Load() {
				continue
			}
			if frame, ok := reasm.push(pkt); ok {
				v.mu.Lock()
				closed := v.closed
				if !closed {
					select {
					case v.recv <- frame:
					default:
					}
				}
				v.mu.Unlock()
			}
		}
	}()
}

func (v *videoInbound) Recv() <-chan videoFrame { return v.recv }

func (v *videoInbound) Close() {
	v.mu.Lock()
	defer v.mu.Unlock()
	if v.closed {
		return
	}
	v.closed = true
	for _, s := range v.stops {
		close(s)
	}
	v.stops = nil
	close(v.recv)
}

// videoSource implements getstream-go-webrtc/track.SampleProvider and sends 640x360 VP8
// keyframes at the configured FPS, recording exact send timestamps when flipped.
type videoSource struct {
	mu       sync.Mutex
	bright   bool
	onFlip   func(bright bool, at time.Time)
	flipped  bool
	duration time.Duration
	closed   bool
}

func newVideoSource(fps int) *videoSource {
	if fps <= 0 {
		fps = 30
	}
	return &videoSource{duration: time.Second / time.Duration(fps)}
}

// SetBright switches the next emitted frame to dark or bright; onFlip is called right
// when that switched frame is handed to the RTP writer so t_send has zero pacing skew!
func (v *videoSource) SetBright(bright bool, onFlip func(bright bool, at time.Time)) {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.bright = bright
	v.onFlip = onFlip
	v.flipped = true
}

func (v *videoSource) NextSample(ctx context.Context) (webrtcmedia.Sample, error) {
	if err := ctx.Err(); err != nil {
		return webrtcmedia.Sample{}, err
	}
	v.mu.Lock()
	if v.closed {
		v.mu.Unlock()
		return webrtcmedia.Sample{}, io.EOF
	}
	bright := v.bright
	var cb func(bool, time.Time)
	if v.flipped {
		cb = v.onFlip
		v.onFlip = nil
		v.flipped = false
	}
	dur := v.duration
	v.mu.Unlock()

	if cb != nil {
		cb(bright, time.Now())
	}
	data := vp8DarkFrame
	if bright {
		data = vp8BrightFrame
	}
	return webrtcmedia.Sample{Data: data, Duration: dur}, nil
}

func (v *videoSource) ForceKeyFrame() error { return nil }
func (v *videoSource) OnBind() error        { return nil }
func (v *videoSource) OnUnbind() error      { return nil }
func (v *videoSource) Close() error {
	v.mu.Lock()
	v.closed = true
	v.mu.Unlock()
	return nil
}

// voicePeer is the minimal audio transport a voice TTFA call needs from either vendor.
type voicePeer interface {
	WaitForAgent(ctx context.Context) error
	SendPCM(pcm []int16) error
	SendPCMWithHook(pcm []int16, onSend func(time.Time)) error
	RecvAudio() <-chan audioFrame
	Dropped() int
	Stats() rtcStats
	Close() error
}

// measureLocalOpusDecodeMs calibrates the median local Opus decode time for one 20 ms frame
// on the current host so one-way network latency estimates can subtract receiver decode time.
func measureLocalOpusDecodeMs(pulse []int16) float64 {
	if len(pulse) == 0 {
		return 0
	}
	speaker := newOpusSpeaker()
	defer speaker.Close()
	pkts, err := speaker.EncodePackets(pulse)
	if err != nil || len(pkts) == 0 {
		return 0
	}
	dec, err := opus.NewDecoder(opus.Config{SampleRate: sampleRate, FrameDuration: opusFrameDuration})
	if err != nil {
		return 0
	}
	const warmup, trials = 5, 20
	samples := make([]float64, 0, trials)
	for i := 0; i < warmup+trials; i++ {
		t0 := time.Now()
		if _, err := dec.Decode(pkts[0]); err != nil {
			return 0
		}
		if i >= warmup {
			samples = append(samples, msSince(t0))
		}
	}
	slices.Sort(samples)
	return medianSorted(samples)
}

// measureLocalVP8DecodeMs calibrates the median local VP8 keyframe decode time on the current
// host using the exact embedded dark/bright frames sent during RTC video probes.
func measureLocalVP8DecodeMs() float64 {
	r := newVP8Reassembler()
	const warmup, trials = 5, 20
	samples := make([]float64, 0, trials)
	for i := 0; i < warmup+trials; i++ {
		frame := vp8DarkFrame
		if i%2 == 1 {
			frame = vp8BrightFrame
		}
		t0 := time.Now()
		if _, err := r.decodeLuma(frame); err != nil {
			return 0
		}
		if i >= warmup {
			samples = append(samples, msSince(t0))
		}
	}
	slices.Sort(samples)
	return medianSorted(samples)
}

func medianSorted(sorted []float64) float64 {
	n := len(sorted)
	if n == 0 {
		return 0
	}
	if n%2 == 1 {
		return sorted[n/2]
	}
	return (sorted[n/2-1] + sorted[n/2]) / 2.0
}
