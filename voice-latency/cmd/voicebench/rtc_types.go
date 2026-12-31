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
	ICERTTMs           float64
	RemoteIP           string
	CandidateType      string
	LocalCandidateType string
}

// extractICEStats reads the selected ICE candidate pair RTT and candidate metadata
// from one or more Pion PeerConnections (falling back deterministically to nominated
// succeeded pairs when TransportStats.SelectedCandidatePairID is absent).
func extractICEStats(pcs ...*webrtc.PeerConnection) rtcStats {
	for _, pc := range pcs {
		if pc == nil {
			continue
		}
		if s := extractICEStatsFromReport(pc.GetStats()); s.ICERTTMs > 0 {
			return s
		}
	}
	var best rtcStats
	for _, pc := range pcs {
		if pc == nil {
			continue
		}
		s := extractICEStatsFromReport(pc.GetStats())
		if s.RemoteIP != "" && best.RemoteIP == "" {
			best = s
		}
	}
	return best
}

func extractICEStatsFromReport(report webrtc.StatsReport) rtcStats {
	locals := map[string]webrtc.ICECandidateStats{}
	remotes := map[string]webrtc.ICECandidateStats{}
	pairs := map[string]webrtc.ICECandidatePairStats{}
	var selectedIDs []string
	for _, stat := range report {
		switch st := stat.(type) {
		case webrtc.ICECandidateStats:
			switch st.Type {
			case webrtc.StatsTypeLocalCandidate:
				locals[st.ID] = st
			case webrtc.StatsTypeRemoteCandidate:
				remotes[st.ID] = st
			}
		case webrtc.ICECandidatePairStats:
			pairs[st.ID] = st
		case webrtc.TransportStats:
			if st.SelectedCandidatePairID != "" && !slices.Contains(selectedIDs, st.SelectedCandidatePairID) {
				selectedIDs = append(selectedIDs, st.SelectedCandidatePairID)
			}
		}
	}

	build := func(pair webrtc.ICECandidatePairStats) rtcStats {
		s := rtcStats{ICERTTMs: pair.CurrentRoundTripTime * 1000}
		if rem, ok := remotes[pair.RemoteCandidateID]; ok {
			s.RemoteIP = rem.IP
			s.CandidateType = rem.CandidateType.String()
		}
		if loc, ok := locals[pair.LocalCandidateID]; ok {
			s.LocalCandidateType = loc.CandidateType.String()
		}
		return s
	}

	slices.Sort(selectedIDs)
	var best rtcStats
	for _, id := range selectedIDs {
		pair, ok := pairs[id]
		if !ok {
			continue
		}
		s := build(pair)
		if s.ICERTTMs > 0 {
			return s
		}
		if best.RemoteIP == "" {
			best = s
		}
	}
	if best.RemoteIP != "" {
		return best
	}

	var fallbackIDs []string
	for id, pair := range pairs {
		if pair.State == webrtc.StatsICECandidatePairStateSucceeded && pair.Nominated {
			fallbackIDs = append(fallbackIDs, id)
		}
	}
	slices.Sort(fallbackIDs)
	for _, id := range fallbackIDs {
		s := build(pairs[id])
		if s.ICERTTMs > 0 {
			return s
		}
		if best.RemoteIP == "" {
			best = s
		}
	}
	return best
}

func combinedCandidateType(st rtcStats) string {
	if st.LocalCandidateType == "relay" || st.CandidateType == "relay" {
		return "relay"
	}
	if st.CandidateType != "" {
		return st.CandidateType
	}
	return st.LocalCandidateType
}

type queuedOpusFrame struct {
	data   []byte
	loud   bool
	onSend func(time.Time)
}

// opusSpeaker encodes 48 kHz mono int16 PCM into 20 ms Opus packets and implements
// getstream-go-webrtc/track.AudioSampleProvider as well as pull-based encoding for LiveKit.
type opusSpeaker struct {
	mu       sync.Mutex
	wake     chan struct{}
	frames   []queuedOpusFrame
	encoder  *opus.Encoder
	speaking bool
	unbound  bool
	closed   bool
}

func newOpusSpeaker() *opusSpeaker {
	return &opusSpeaker{
		wake: make(chan struct{}, 1),
	}
}

func (s *opusSpeaker) signalWake() {
	select {
	case s.wake <- struct{}{}:
	default:
	}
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
	loud := frameRMS(pcm) >= 100
	const backpressureTimeout = 2 * time.Second
	s.mu.Lock()
	if s.closed || s.unbound {
		s.mu.Unlock()
		return errors.New("speaker closed or unbound")
	}
	for idx, pkt := range pkts {
		var cb func(time.Time)
		if idx == 0 {
			cb = onFirstSend
		}
		s.frames = append(s.frames, queuedOpusFrame{data: pkt, loud: loud, onSend: cb})
	}
	for len(s.frames) > playoutFrames && !s.closed && !s.unbound {
		s.mu.Unlock()
		timer := time.NewTimer(backpressureTimeout)
		select {
		case <-s.wake:
			timer.Stop()
		case <-timer.C:
			return errors.New("speaker backpressure timeout")
		}
		s.mu.Lock()
	}
	err = nil
	if s.closed || s.unbound {
		err = errors.New("speaker closed or unbound")
	}
	s.mu.Unlock()
	return err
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
	s.speaking = qf.loud
	s.signalWake()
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

func (s *opusSpeaker) OnBind() error {
	s.mu.Lock()
	s.unbound = false
	s.mu.Unlock()
	return nil
}

func (s *opusSpeaker) OnUnbind() error {
	s.mu.Lock()
	s.unbound = true
	s.frames = nil
	s.speaking = false
	s.signalWake()
	s.mu.Unlock()
	return nil
}

func (s *opusSpeaker) Close() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return nil
	}
	s.closed = true
	s.frames = nil
	s.encoder = nil
	s.speaking = false
	s.signalWake()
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

// videoSource implements getstream-go-webrtc/track.SampleProvider and sends a realistic
// 1280x720 @ 30 fps VP8 GOP: multi-packet keyframes on start, probe flips, PLI/FIR, and
// every 4-second idle GOP interval, with libvpx P-frames in between.
type videoSource struct {
	mu               sync.Mutex
	bright           bool
	onFlip           func(bright bool, at time.Time)
	flipped          bool
	forceKey         bool
	flipSentAt       time.Time
	nextKeyAfterFlip time.Time
	gopFrames        int
	frameCount       int
	sinceKey         int
	duration         time.Duration
	closed           bool
}

func newVideoSource(fps int) *videoSource {
	if fps <= 0 {
		fps = 30
	}
	return &videoSource{
		gopFrames: fps * 4, // 4-second idle GOP (> 3s probe timeout so lost flips never alias a periodic keyframe)
		duration:  time.Second / time.Duration(fps),
	}
}

// SetBright switches the next emitted frame to dark or bright (always as a keyframe);
// onFlip is called right when that switched frame is handed to the RTP writer.
func (v *videoSource) SetBright(bright bool, onFlip func(bright bool, at time.Time)) {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.bright = bright
	v.onFlip = onFlip
	v.flipped = true
}

// SubsequentKeyAfter returns when the first non-flip keyframe (PLI/FIR or periodic GOP)
// was emitted after sentAt, so a lost flip keyframe cannot be miscounted as a recovery RTT.
func (v *videoSource) SubsequentKeyAfter(sentAt time.Time) time.Time {
	v.mu.Lock()
	defer v.mu.Unlock()
	if !v.nextKeyAfterFlip.IsZero() && v.nextKeyAfterFlip.After(sentAt) {
		return v.nextKeyAfterFlip
	}
	return time.Time{}
}

func (v *videoSource) NextSample(ctx context.Context) (webrtcmedia.Sample, error) {
	if err := ctx.Err(); err != nil {
		return webrtcmedia.Sample{}, err
	}
	now := time.Now()
	v.mu.Lock()
	if v.closed {
		v.mu.Unlock()
		return webrtcmedia.Sample{}, io.EOF
	}
	bright := v.bright
	wasFlipped := v.flipped
	sendKey := v.frameCount == 0 || wasFlipped || v.forceKey || v.sinceKey >= v.gopFrames
	v.frameCount++
	if sendKey {
		v.sinceKey = 0
		v.forceKey = false
	} else {
		v.sinceKey++
	}
	if wasFlipped {
		v.flipSentAt = now
		v.nextKeyAfterFlip = time.Time{}
	} else if sendKey && !v.flipSentAt.IsZero() && v.nextKeyAfterFlip.IsZero() {
		v.nextKeyAfterFlip = now
	}
	var cb func(bool, time.Time)
	if wasFlipped {
		cb = v.onFlip
		v.onFlip = nil
		v.flipped = false
	}
	dur := v.duration
	v.mu.Unlock()

	if cb != nil {
		cb(bright, now)
	}
	var data []byte
	switch {
	case sendKey && bright:
		data = vp8BrightFrame
	case sendKey:
		data = vp8DarkFrame
	case bright:
		data = vp8BrightDelta
	default:
		data = vp8DarkDelta
	}
	return webrtcmedia.Sample{Data: data, Duration: dur}, nil
}

func (v *videoSource) ForceKeyFrame() error {
	v.mu.Lock()
	v.forceKey = true
	v.mu.Unlock()
	return nil
}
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
	ReadinessFallback() bool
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
