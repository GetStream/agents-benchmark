package main

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"math"
	"math/rand"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/pion/rtp"
	"github.com/pion/webrtc/v4"
)

func TestVP8EmbeddedKeyframesDecodeToDistinctLuma(t *testing.T) {
	if len(vp8DarkFrame) < 15000 || len(vp8DarkFrame) > 30000 {
		t.Errorf("expected 720p multi-packet dark VP8 keyframe in [15000, 30000] bytes, got %d", len(vp8DarkFrame))
	}
	if len(vp8BrightFrame) < 15000 || len(vp8BrightFrame) > 30000 {
		t.Errorf("expected 720p multi-packet bright VP8 keyframe in [15000, 30000] bytes, got %d", len(vp8BrightFrame))
	}
	if len(vp8DarkDelta) == 0 || vp8DarkDelta[0]&1 != 1 {
		t.Errorf("expected valid dark VP8 P-frame (interframe bit set), got len=%d", len(vp8DarkDelta))
	}
	if len(vp8BrightDelta) == 0 || vp8BrightDelta[0]&1 != 1 {
		t.Errorf("expected valid bright VP8 P-frame (interframe bit set), got len=%d", len(vp8BrightDelta))
	}
	if vp8DarkFrame[0]&1 != 0 || vp8BrightFrame[0]&1 != 0 {
		t.Errorf("expected VP8 keyframes with bit 0 == 0")
	}
	r := newVP8Reassembler()
	dark, err := r.decodeLuma(vp8DarkFrame)
	if err != nil {
		t.Fatalf("decode dark keyframe: %v", err)
	}
	bright, err := r.decodeLuma(vp8BrightFrame)
	if err != nil {
		t.Fatalf("decode bright keyframe: %v", err)
	}
	if dark >= 64 {
		t.Errorf("expected dark mean luma < 64, got %d", dark)
	}
	if bright <= 192 {
		t.Errorf("expected bright mean luma > 192, got %d", bright)
	}
}

func TestWAVRoundTripAndTrim(t *testing.T) {
	silence := make([]int16, frameSamples*5)
	tone := toneSamples(frameSamples*4, 440, 6000)
	full := append(append(append([]int16{}, silence...), tone...), silence...)

	wav := encodeWAV(full, sampleRate)
	decoded, err := decodeWAV(wav)
	if err != nil {
		t.Fatalf("decodeWAV: %v", err)
	}
	if len(decoded) != len(full) {
		t.Fatalf("decoded len %d != %d", len(decoded), len(full))
	}
	trimmed := trimSilence(decoded, 300)
	// 4 tone frames + 1 lead-in + 1 tail frame = 6 frames.
	if len(trimmed) != frameSamples*6 {
		t.Errorf("trimmed len = %d samples (%d frames), want %d frames", len(trimmed), len(trimmed)/frameSamples, 6)
	}
}

func TestQuestionPassedSpokenVariants(t *testing.T) {
	q := Question{ID: "k01"}
	q.Expect.MustContain = []string{"$15"}
	if !q.passed("The Team plan costs 15 dollars per person when billed monthly.") {
		t.Error("expected spoken '15 dollars' to match '$15'")
	}
	if q.passed("The Team plan costs twelve dollars per person.") {
		t.Error("unexpected match for wrong price")
	}
	q4 := Question{ID: "k04"}
	q4.Expect.MustContain = []string{"2 GB"}
	if !q4.passed("On the business plan, the maximum file upload size is two gigabytes.") {
		t.Error("expected spoken 'two gigabytes' to match '2 GB'")
	}
}

func TestPercentileLinearInterpolation(t *testing.T) {
	// Even N=16 matches the europe-west4 Stream distribution where sorted[7]=1518.9 and sorted[8]=1897.9.
	vals := []float64{
		1237, 1357, 1359, 1398, 1418, 1437, 1498, 1518.9,
		1897.9, 2138, 2738, 3078, 3439, 3618, 3677, 4598,
	}
	gotP50 := percentile(vals, 50)
	wantP50 := (1518.9 + 1897.9) / 2.0
	if math.Abs(gotP50-wantP50) > 1e-6 {
		t.Errorf("p50 = %.4f, want %.4f", gotP50, wantP50)
	}
	gotP95 := percentile(vals, 95)
	// pos = 0.95 * 15 = 14.25 -> 3677 + 0.25*(4598 - 3677) = 3907.25
	wantP95 := 3677 + 0.25*(4598-3677)
	if math.Abs(gotP95-wantP95) > 1e-6 {
		t.Errorf("p95 = %.4f, want %.4f", gotP95, wantP95)
	}
	if !math.IsNaN(percentile(nil, 50)) {
		t.Errorf("expected NaN for empty input")
	}
	if got := percentile([]float64{42}, 95); got != 42 {
		t.Errorf("singleton p95 = %v, want 42", got)
	}
}

func TestRound1(t *testing.T) {
	cases := []struct{ in, want float64 }{
		{0, 0},
		{1.24, 1.2},
		{1.26, 1.3},
		{-1.26, -1.3},
		{-0.04, 0},
	}
	for _, tc := range cases {
		if got := round1(tc.in); got != tc.want {
			t.Errorf("round1(%v) = %v, want %v", tc.in, got, tc.want)
		}
	}
}

func TestVideoInboundSetDecodeEnabled(t *testing.T) {
	v := newVideoInbound()
	defer v.Close()
	if !v.decodeEnabled.Load() {
		t.Fatal("expected decodeEnabled to default to true")
	}
	v.SetDecodeEnabled(false)
	if v.decodeEnabled.Load() {
		t.Fatal("expected decodeEnabled to be false after SetDecodeEnabled(false)")
	}
	v.SetDecodeEnabled(true)
	if !v.decodeEnabled.Load() {
		t.Fatal("expected decodeEnabled to be true after SetDecodeEnabled(true)")
	}
}

func TestOpusSpeakerWritePCMWithHookFiresAfterEncodeOnPull(t *testing.T) {
	s := newOpusSpeaker()
	defer s.Close()
	pulse := toneSamples(frameSamples, 1000, 14000)

	var hookedAt time.Time
	beforeWrite := time.Now()
	if err := s.WritePCMWithHook(pulse, func(at time.Time) { hookedAt = at }); err != nil {
		t.Fatalf("WritePCMWithHook: %v", err)
	}
	if !hookedAt.IsZero() {
		t.Fatalf("hook fired during enqueue before NextSample pulled the packet")
	}
	afterWrite := time.Now()
	if _, err := s.NextSample(context.Background()); err != nil {
		t.Fatalf("NextSample: %v", err)
	}
	if hookedAt.IsZero() {
		t.Fatal("expected hook to fire when NextSample pulled the packet")
	}
	if hookedAt.Before(beforeWrite) || hookedAt.Before(afterWrite) {
		t.Errorf("expected hook timestamp >= enqueue completion (%v), got %v", afterWrite, hookedAt)
	}
}

func TestReportRendersNewSchemaAndLegacySchema(t *testing.T) {
	dir := t.TempDir()
	// Write a minimal synthetic report directory with new schema (setup split, join trials, local_decode_ms, both vendors).
	writeLines := func(name string, rows []any) {
		t.Helper()
		var buf bytes.Buffer
		enc := json.NewEncoder(&buf)
		for _, r := range rows {
			if err := enc.Encode(r); err != nil {
				t.Fatalf("encode %s: %v", name, err)
			}
		}
		if err := os.WriteFile(filepath.Join(dir, name), buf.Bytes(), 0o644); err != nil {
			t.Fatalf("write %s: %v", name, err)
		}
	}
	writeLines("voice-us-east4.jsonl", []any{
		VoiceRecord{Region: "us-east4", Framework: "stream", Index: 0, QuestionID: "k01", SetupMs: 500, SetupAPIMs: 200, SetupRTCMs: 300, TTFAMs: 1200, TotalMs: 5000, MaxGapMs: 300, Passed: true},
		VoiceRecord{Region: "us-east4", Framework: "stream", Index: 1, QuestionID: "k02", SetupMs: 520, SetupAPIMs: 210, SetupRTCMs: 310, TTFAMs: 1400, TotalMs: 5200, MaxGapMs: 350, Passed: true},
		VoiceRecord{Region: "us-east4", Framework: "livekit", Index: 0, QuestionID: "k01", SetupMs: 450, SetupAPIMs: 0, SetupRTCMs: 450, TTFAMs: 1500, TotalMs: 5500, MaxGapMs: 320, Passed: true},
		VoiceRecord{Region: "us-east4", Framework: "livekit", Index: 1, QuestionID: "k02", SetupMs: 470, SetupAPIMs: 0, SetupRTCMs: 470, TTFAMs: 1600, TotalMs: 5600, MaxGapMs: 340, Passed: true},
	})
	fPtr := func(v float64) *float64 { return &v }
	writeLines("rtc-us-east4.jsonl", []any{
		RTCRecord{Region: "us-east4", Framework: "stream", Media: "join", Index: 0, JoinMs: 220, SubscribeMs: 50, JoinSubscribeMs: 270, ICERTTMs: 1.5},
		RTCRecord{Region: "us-east4", Framework: "livekit", Media: "join", Index: 0, JoinMs: 300, SubscribeMs: 60, JoinSubscribeMs: 360, ICERTTMs: 2.0},
		// local_decode_ms == 0.0 (fast Opus decode rounded to 0.0) must still keep one_way_net_est_ms.
		RTCRecord{Region: "us-east4", Framework: "stream", Media: "audio", Index: 0, RoundTripMs: 2.4, LocalDecodeMs: fPtr(0.0), NetRTTEstMs: fPtr(2.4), OneWayNetEstMs: fPtr(1.2), ICERTTMs: 1.5},
		RTCRecord{Region: "us-east4", Framework: "livekit", Media: "audio", Index: 0, RoundTripMs: 2.8, LocalDecodeMs: fPtr(0.4), NetRTTEstMs: fPtr(2.4), OneWayNetEstMs: fPtr(1.2), ICERTTMs: 2.0},
	})

	capture := func() string {
		t.Helper()
		old := os.Stdout
		r, w, err := os.Pipe()
		if err != nil {
			t.Fatal(err)
		}
		os.Stdout = w
		err = report([]string{"-dir", dir})
		w.Close()
		os.Stdout = old
		if err != nil {
			t.Fatalf("report: %v", err)
		}
		out, _ := io.ReadAll(r)
		return string(out)
	}

	out := capture()
	for _, want := range []string{
		"Setup API p50",
		"Setup RTC p50",
		"Max pause p95",
		"Voice TTFA Difference (LiveKit − Stream, 95% Paired Bootstrap CI)",
		"| Scope | Paired N | Diff of medians (95% CI) | Median paired diff (95% CI) | Mean diff (95% CI) |",
		"Voice Setup Difference (LiveKit − Stream, 95% Paired Bootstrap CI)",
		"RTC Connection Setup (Independent Interleaved Join + Subscribe Trials)",
		"RTC Join + Subscribe Difference (LiveKit − Stream, 95% Paired Bootstrap CI)",
		"Local decode",
		"Approx. 1-way",
		"0 ms",   // SetupAPIMs == 0 for LiveKit should render "0 ms", not "n/a"
		"0.0 ms", // LocalDecodeMs == 0.0 should render "0.0 ms", not "n/a"
		"1.2 ms", // OneWayNetEstMs retained even when LocalDecodeMs rounded to 0.0
	} {
		if !strings.Contains(out, want) {
			t.Errorf("report output missing %q:\n%s", want, out)
		}
	}
}

func TestBootstrapPairedDiffCI(t *testing.T) {
	// Constant per-call offset (+250 ms) must produce zero CI width when pairs are resampled together.
	pairs := []ttfaPair{
		{stream: 1000, livekit: 1250},
		{stream: 1500, livekit: 1750},
		{stream: 2200, livekit: 2450},
		{stream: 3100, livekit: 3350},
	}
	rng := rand.New(rand.NewSource(42))
	medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, diffOfMedians)
	if medDiff != 250 || medLo != 250 || medHi != 250 {
		t.Errorf("diffOfMedians paired bootstrap: got diff=%v [%v, %v], want 250 [250, 250]", medDiff, medLo, medHi)
	}
	pmedDiff, pmedLo, pmedHi := bootstrapPairedDiffCI(rng, pairs, medianPairedDiff)
	if pmedDiff != 250 || pmedLo != 250 || pmedHi != 250 {
		t.Errorf("medianPairedDiff paired bootstrap: got diff=%v [%v, %v], want 250 [250, 250]", pmedDiff, pmedLo, pmedHi)
	}
	avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, diffOfMeans)
	if avgDiff != 250 || avgLo != 250 || avgHi != 250 {
		t.Errorf("diffOfMeans paired bootstrap: got diff=%v [%v, %v], want 250 [250, 250]", avgDiff, avgLo, avgHi)
	}

	// Verify stratified pooled bootstrap preserves regional pair counts and handles medianPairedDiff.
	byRegTest := map[string][]ttfaPair{
		"us-east4":     {{stream: 1000, livekit: 1200}, {stream: 1100, livekit: 1300}},
		"europe-west4": {{stream: 2000, livekit: 2200}},
	}
	sDiff, sLo, sHi := bootstrapStratifiedPairedDiffCI(rng, []string{"us-east4", "europe-west4"}, byRegTest, medianPairedDiff)
	if sDiff != 200 || sLo != 200 || sHi != 200 {
		t.Errorf("stratified medianPairedDiff: got %v [%v, %v], want 200 [200, 200]", sDiff, sLo, sHi)
	}

	recs := []VoiceRecord{
		{Region: "europe-west4", Framework: "stream", Index: 2, QuestionID: "k03", TTFAMs: 1400},
		{Region: "europe-west4", Framework: "livekit", Index: 2, QuestionID: "k03", TTFAMs: 1600},
		{Region: "us-east4", Framework: "stream", Index: 0, QuestionID: "k01", Warmup: true, TTFAMs: 900},
		{Region: "us-east4", Framework: "livekit", Index: 0, QuestionID: "k01", Warmup: true, TTFAMs: 950},
		{Region: "us-east4", Framework: "stream", Index: 1, QuestionID: "k02", TTFAMs: 1100},
		{Region: "us-east4", Framework: "livekit", Index: 1, QuestionID: "k02", Error: "timeout", TTFAMs: 0},
		{Region: "us-east4", Framework: "stream", Index: 3, QuestionID: "k04", TTFAMs: 1300},
		{Region: "us-east4", Framework: "stream", Index: 2, QuestionID: "k03", TTFAMs: 1200},
		{Region: "us-east4", Framework: "livekit", Index: 2, QuestionID: "k03", TTFAMs: 1500},
		{Region: "us-east4", Framework: "stream", Index: 10, QuestionID: "k03", TTFAMs: 1050},
		{Region: "us-east4", Framework: "livekit", Index: 10, QuestionID: "k03", TTFAMs: 1250},
		// Duplicate successful record for the same (region, index, framework) must exclude the slot.
		{Region: "us-east4", Framework: "stream", Index: 11, QuestionID: "k04", TTFAMs: 1100},
		{Region: "us-east4", Framework: "stream", Index: 11, QuestionID: "k04", TTFAMs: 1150},
		{Region: "us-east4", Framework: "livekit", Index: 11, QuestionID: "k04", TTFAMs: 1300},
		// Mismatched QuestionID at the same (region, index) must exclude the slot.
		{Region: "us-east4", Framework: "stream", Index: 12, QuestionID: "k05", TTFAMs: 1200},
		{Region: "us-east4", Framework: "livekit", Index: 12, QuestionID: "k06", TTFAMs: 1400},
	}
	regions, byRegion, pooled, audit := matchVoicePairs(recs)
	if len(regions) != 2 || regions[0] != "us-east4" || regions[1] != "europe-west4" {
		t.Fatalf("unexpected regions order: %v", regions)
	}
	if len(byRegion["us-east4"]) != 2 || byRegion["us-east4"][0].stream != 1200 || byRegion["us-east4"][1].stream != 1050 {
		t.Errorf("unexpected us-east4 pairs: %+v", byRegion["us-east4"])
	}
	if len(byRegion["europe-west4"]) != 1 || byRegion["europe-west4"][0] != (ttfaPair{stream: 1400, livekit: 1600}) {
		t.Errorf("unexpected europe-west4 pairs: %+v", byRegion["europe-west4"])
	}
	if len(pooled) != 3 {
		t.Errorf("expected 3 pooled pairs, got %d (%+v)", len(pooled), pooled)
	}
	if audit.matched != 3 || audit.streamOnly != 1 || audit.errored != 1 || audit.ambiguous != 2 {
		t.Errorf("unexpected audit: %+v", audit)
	}
}

func TestReportMixedLegacyAndNewSetupSplit(t *testing.T) {
	dir := t.TempDir()
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	rows := []VoiceRecord{
		{Region: "us-east4", Framework: "stream", Index: 0, SetupMs: 500, SetupAPIMs: 200, SetupRTCMs: 300, TTFAMs: 1200, TotalMs: 4000, MaxGapMs: 200, Passed: true},
		{Region: "us-east4", Framework: "stream", Index: 1, SetupMs: 540, SetupAPIMs: 220, SetupRTCMs: 320, TTFAMs: 1300, TotalMs: 4100, MaxGapMs: 220, Passed: true},
		// Legacy record (both split fields 0) must be excluded from Setup API/RTC medians.
		{Region: "us-east4", Framework: "stream", Index: 2, SetupMs: 500, TTFAMs: 1250, TotalMs: 4050, MaxGapMs: 210, Passed: true},
		// LiveKit's intentional SetupAPIMs == 0 must be preserved because SetupRTCMs > 0.
		{Region: "us-east4", Framework: "livekit", Index: 0, SetupMs: 450, SetupAPIMs: 0, SetupRTCMs: 450, TTFAMs: 1400, TotalMs: 4200, MaxGapMs: 230, Passed: true},
		// Region with only legacy records must render n/a for both split columns.
		{Region: "us-west2", Framework: "stream", Index: 0, SetupMs: 700, TTFAMs: 1500, TotalMs: 4500, MaxGapMs: 250, Passed: true},
	}
	for _, r := range rows {
		if err := enc.Encode(r); err != nil {
			t.Fatalf("encode: %v", err)
		}
	}
	if err := os.WriteFile(filepath.Join(dir, "voice-mixed.jsonl"), buf.Bytes(), 0o644); err != nil {
		t.Fatalf("write: %v", err)
	}

	old := os.Stdout
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	os.Stdout = w
	err = report([]string{"-dir", dir})
	w.Close()
	os.Stdout = old
	if err != nil {
		t.Fatalf("report: %v", err)
	}
	raw, _ := io.ReadAll(r)
	out := string(raw)

	for _, want := range []string{
		"| us-east4 | stream | 3 | 0 | 3/3 | 1250 ms | 1250 ms | 1295 ms | 4050 ms | 500 ms | 210 ms | 310 ms | 219 ms |",
		"| us-east4 | livekit | 1 | 0 | 1/1 | 1400 ms | 1400 ms | 1400 ms | 4200 ms | 450 ms | 0 ms | 450 ms | 230 ms |",
		"| us-west2 | stream | 1 | 0 | 1/1 | 1500 ms | 1500 ms | 1500 ms | 4500 ms | 700 ms | n/a | n/a | 250 ms |",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("mixed setup report missing %q:\n%s", want, out)
		}
	}
}

func TestOpusSpeakerUnblocksOnUnbindAndCloseAndTracksAudioLevel(t *testing.T) {
	s := newOpusSpeaker()
	defer s.Close()
	silence := make([]int16, frameSamples)
	tone := toneSamples(frameSamples, 1000, 12000)

	// Silence must report audioLevelSilent, loud frames audioLevelSpeaking.
	if err := s.WritePCM(silence); err != nil {
		t.Fatalf("write silence: %v", err)
	}
	if _, err := s.NextSample(context.Background()); err != nil {
		t.Fatalf("pull silence: %v", err)
	}
	if got := s.CurrentAudioLevel(); got != audioLevelSilent {
		t.Errorf("silence audio level: got %d, want %d", got, audioLevelSilent)
	}
	if err := s.WritePCM(tone); err != nil {
		t.Fatalf("write tone: %v", err)
	}
	if _, err := s.NextSample(context.Background()); err != nil {
		t.Fatalf("pull tone: %v", err)
	}
	if got := s.CurrentAudioLevel(); got != audioLevelSpeaking {
		t.Errorf("tone audio level: got %d, want %d", got, audioLevelSpeaking)
	}

	// Fill > playoutFrames with no consumer; OnUnbind must unblock the writer promptly.
	done := make(chan error, 1)
	go func() {
		for i := 0; i < playoutFrames+5; i++ {
			if err := s.WritePCM(silence); err != nil {
				done <- err
				return
			}
		}
		done <- nil
	}()
	time.Sleep(50 * time.Millisecond)
	_ = s.OnUnbind()
	select {
	case err := <-done:
		if err == nil {
			t.Fatal("expected blocked writer to return error after OnUnbind")
		}
	case <-time.After(1 * time.Second):
		t.Fatal("writer stayed deadlocked after OnUnbind")
	}

	// Rebind, refill, and confirm Close also unblocks.
	_ = s.OnBind()
	done2 := make(chan error, 1)
	go func() {
		for i := 0; i < playoutFrames+5; i++ {
			if err := s.WritePCM(silence); err != nil {
				done2 <- err
				return
			}
		}
		done2 <- nil
	}()
	time.Sleep(50 * time.Millisecond)
	_ = s.Close()
	select {
	case err := <-done2:
		if err == nil {
			t.Fatal("expected blocked writer to return error after Close")
		}
	case <-time.After(1 * time.Second):
		t.Fatal("writer stayed deadlocked after Close")
	}
}

func TestVP8ReassemblerSequenceContinuityAndWrap(t *testing.T) {
	packetize := func(frame []byte, ts uint32, startSeq uint16) []*rtp.Packet {
		const chunkSize = 1100
		var pkts []*rtp.Packet
		seq := startSeq
		for off := 0; off < len(frame); off += chunkSize {
			end := min(off+chunkSize, len(frame))
			desc := byte(0x00)
			if off == 0 {
				desc = 0x10 // S=1, PID=0
			}
			payload := append([]byte{desc}, frame[off:end]...)
			pkts = append(pkts, &rtp.Packet{
				Header: rtp.Header{
					Marker:         end == len(frame),
					SequenceNumber: seq,
					Timestamp:      ts,
				},
				Payload: payload,
			})
			seq++
		}
		return pkts
	}

	r := newVP8Reassembler()
	// 1. Sequence wrap across 65535 -> 0 must succeed.
	pkts := packetize(vp8DarkFrame, 90000, 65534)
	var got videoFrame
	var ok bool
	for _, p := range pkts {
		if f, done := r.push(p); done {
			got, ok = f, true
		}
	}
	if !ok || got.Luma >= 64 {
		t.Fatalf("wrap reassembly failed: ok=%v luma=%d", ok, got.Luma)
	}

	// 2. Replayed timestamp must be rejected.
	for _, p := range pkts {
		if _, done := r.push(p); done {
			t.Fatal("replayed VP8 timestamp should be rejected")
		}
	}

	// 3. Missing middle packet must drop frame.
	pkts2 := packetize(vp8BrightFrame, 180000, 100)
	if len(pkts2) < 3 {
		t.Fatalf("expected multi-packet bright frame, got %d packets", len(pkts2))
	}
	for i, p := range pkts2 {
		if i == 1 {
			continue // drop middle packet
		}
		if _, done := r.push(p); done {
			t.Fatal("VP8 frame with missing middle packet should be dropped")
		}
	}

	// 4. Duplicate packet must drop frame.
	pkts3 := packetize(vp8BrightFrame, 270000, 200)
	for i, p := range pkts3 {
		if _, done := r.push(p); done {
			t.Fatal("VP8 frame with duplicate packet should be dropped")
		}
		if i == 0 {
			if _, done := r.push(p); done {
				t.Fatal("duplicate first packet should be rejected")
			}
		}
	}

	// 5. Packetized P-frame must be skipped without emitting a luma event, and following keyframe still decodes.
	for _, p := range packetize(vp8DarkDelta, 360000, 300) {
		if _, done := r.push(p); done {
			t.Fatal("VP8 P-frame must not emit a decoded keyframe luma event")
		}
	}
	gotKey := false
	for _, p := range packetize(vp8BrightFrame, 363000, 310) {
		if f, done := r.push(p); done {
			gotKey = f.Luma > 192
		}
	}
	if !gotKey {
		t.Fatal("expected bright keyframe following P-frame to decode")
	}
}

func TestVideoSourceGOPAndForceKeyFrame(t *testing.T) {
	src := newVideoSource(30)
	ctx := context.Background()

	// Frame 0 must be a dark keyframe.
	s0, err := src.NextSample(ctx)
	if err != nil || s0.Data[0]&1 != 0 || len(s0.Data) != len(vp8DarkFrame) {
		t.Fatalf("frame 0: expected dark keyframe, got err=%v len=%d", err, len(s0.Data))
	}
	// Frames 1..29 must be dark P-frames.
	for i := 1; i < 30; i++ {
		si, err := src.NextSample(ctx)
		if err != nil || si.Data[0]&1 != 1 || len(si.Data) != len(vp8DarkDelta) {
			t.Fatalf("frame %d: expected dark P-frame, got err=%v len=%d", i, err, len(si.Data))
		}
	}
	// ForceKeyFrame must trigger a keyframe on the very next sample.
	_ = src.ForceKeyFrame()
	sf, err := src.NextSample(ctx)
	if err != nil || sf.Data[0]&1 != 0 || len(sf.Data) != len(vp8DarkFrame) {
		t.Fatalf("forced keyframe: got err=%v len=%d", err, len(sf.Data))
	}
	// SetBright must emit a bright keyframe, fire callback, and clear SubsequentKeyAfter.
	var flipAt time.Time
	src.SetBright(true, func(bright bool, at time.Time) {
		if bright {
			flipAt = at
		}
	})
	sb, err := src.NextSample(ctx)
	if err != nil || flipAt.IsZero() || sb.Data[0]&1 != 0 || len(sb.Data) != len(vp8BrightFrame) {
		t.Fatalf("SetBright keyframe: err=%v flipAt=%v len=%d", err, flipAt, len(sb.Data))
	}
	if sub := src.SubsequentKeyAfter(flipAt); !sub.IsZero() {
		t.Fatalf("expected no subsequent keyframe immediately after flip, got %v", sub)
	}
	// 120 P-frames (4 s idle GOP at 30 fps) followed by a periodic bright keyframe.
	for i := 0; i < 120; i++ {
		si, err := src.NextSample(ctx)
		if err != nil || si.Data[0]&1 != 1 {
			t.Fatalf("gop delta %d: expected P-frame, got err=%v tag0=0x%x", i, err, si.Data[0])
		}
	}
	sp, err := src.NextSample(ctx)
	if err != nil || sp.Data[0]&1 != 0 || len(sp.Data) != len(vp8BrightFrame) {
		t.Fatalf("periodic keyframe: expected bright keyframe, got err=%v len=%d", err, len(sp.Data))
	}
	if sub := src.SubsequentKeyAfter(flipAt); sub.IsZero() || !sub.After(flipAt) {
		t.Fatalf("expected SubsequentKeyAfter(flipAt) to record recovery keyframe, got %v (flipAt=%v)", sub, flipAt)
	}
}

func TestQuestionPassedTokenBoundaries(t *testing.T) {
	var q15, q2gb, q100 Question
	q15.Expect.MustContain = []string{"$15"}
	q2gb.Expect.MustContain = []string{"2 GB"}
	q100.Expect.MustContain = []string{"100"}

	if q15.passed("The plan costs $150 per month.") {
		t.Error("$15 must not match $150")
	}
	if !q15.passed("The plan costs $15 per month.") || !q15.passed("It is 15 dollars.") {
		t.Error("$15 should match valid phrasing")
	}
	if q2gb.passed("You can upload up to 12 GB.") {
		t.Error("2 GB must not match 12 GB")
	}
	if !q2gb.passed("Max file size is 2 gigabytes.") {
		t.Error("2 GB should match spoken variant")
	}
	if q100.passed("Up to 1000 requests per minute.") {
		t.Error("100 must not match 1000")
	}
	if !q100.passed("Up to 100 requests per minute.") {
		t.Error("100 should match exact number")
	}
	var qEmpty Question
	qEmpty.Expect.MustContain = []string{""}
	if qEmpty.passed("anything") {
		t.Error("empty expectation must not match")
	}
}

func TestRescoreSafetyAndAtomicPreserve(t *testing.T) {
	dir := t.TempDir()
	qFile := filepath.Join(dir, "questions.yaml")
	if err := os.WriteFile(qFile, []byte("questions:\n  - id: k01\n    category: knowledge\n    question: q\n    expect:\n      must_contain: [\"$15\"]\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	// RTC file must be refused untouched.
	rtcFile := filepath.Join(dir, "rtc.jsonl")
	origRTC := "{\"media\":\"audio\",\"round_trip_ms\":2.5}\n"
	if err := os.WriteFile(rtcFile, []byte(origRTC), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := rescore([]string{"-questions", qFile, rtcFile}); err == nil {
		t.Fatal("expected rescore to reject RTC JSONL")
	}
	if after, _ := os.ReadFile(rtcFile); string(after) != origRTC {
		t.Fatalf("RTC JSONL was modified: got %q", string(after))
	}

	// Voice file must preserve unknown fields while updating passed & answer_status.
	voiceFile := filepath.Join(dir, "voice.jsonl")
	line := `{"framework":"stream","question_id":"k01","reply":"It costs $150.","passed":true,"custom_keep":"hello"}` + "\n"
	if err := os.WriteFile(voiceFile, []byte(line), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := rescore([]string{"-questions", qFile, voiceFile}); err != nil {
		t.Fatalf("rescore voice: %v", err)
	}
	gotBytes, err := os.ReadFile(voiceFile)
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(bytes.TrimSpace(gotBytes), &m); err != nil {
		t.Fatalf("parse rescored voice: %v", err)
	}
	if m["custom_keep"] != "hello" {
		t.Errorf("unknown field lost: %+v", m)
	}
	if m["passed"] != false || m["answer_status"] != "failed" {
		t.Errorf("expected passed=false answer_status=failed, got %+v", m)
	}
}

func TestConfigValidateAndExtractICEStats(t *testing.T) {
	cfg, err := loadConfig("../../config.yaml")
	if err != nil {
		t.Fatalf("load config.yaml: %v", err)
	}
	if err := cfg.Validate(); err != nil {
		t.Fatalf("expected repo config.yaml to be valid: %v", err)
	}
	bad := cfg
	bad.RTC.VideoFPS = 0
	if err := bad.Validate(); err == nil {
		t.Error("expected VideoFPS=0 to fail validation")
	}
	bad = cfg
	bad.Voice.Warmup = bad.Voice.Calls
	if err := bad.Validate(); err == nil {
		t.Error("expected Warmup==Calls to fail validation")
	}

	rep := webrtc.StatsReport{
		"loc-1": webrtc.ICECandidateStats{ID: "loc-1", Type: webrtc.StatsTypeLocalCandidate, CandidateType: webrtc.ICECandidateTypeRelay},
		"rem-1": webrtc.ICECandidateStats{ID: "rem-1", Type: webrtc.StatsTypeRemoteCandidate, IP: "1.2.3.4", CandidateType: webrtc.ICECandidateTypeHost},
		"rem-2": webrtc.ICECandidateStats{ID: "rem-2", Type: webrtc.StatsTypeRemoteCandidate, IP: "5.6.7.8", CandidateType: webrtc.ICECandidateTypeHost},
		"p-other": webrtc.ICECandidatePairStats{
			ID:                   "p-other",
			State:                webrtc.StatsICECandidatePairStateSucceeded,
			Nominated:            true,
			RemoteCandidateID:    "rem-2",
			CurrentRoundTripTime: 0.099,
		},
		"p-selected": webrtc.ICECandidatePairStats{
			ID:                   "p-selected",
			State:                webrtc.StatsICECandidatePairStateSucceeded,
			Nominated:            true,
			LocalCandidateID:     "loc-1",
			RemoteCandidateID:    "rem-1",
			CurrentRoundTripTime: 0.012,
		},
		"t-1": webrtc.TransportStats{ID: "t-1", SelectedCandidatePairID: "p-selected"},
	}
	st := extractICEStatsFromReport(rep)
	if st.RemoteIP != "1.2.3.4" || math.Abs(st.ICERTTMs-12.0) > 1e-6 || combinedCandidateType(st) != "relay" {
		t.Errorf("unexpected selected ICE stats: %+v (combined=%s)", st, combinedCandidateType(st))
	}
}

func TestReportShowsRTCSetupErrorsAndSeparatesASRError(t *testing.T) {
	dir := t.TempDir()
	writeLines := func(name string, rows []any) {
		var buf bytes.Buffer
		enc := json.NewEncoder(&buf)
		for _, r := range rows {
			if err := enc.Encode(r); err != nil {
				t.Fatal(err)
			}
		}
		if err := os.WriteFile(filepath.Join(dir, name), buf.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	writeLines("voice-us-east4.jsonl", []any{
		VoiceRecord{Region: "us-east4", Framework: "stream", Index: 0, QuestionID: "k01", TTFAMs: 1000, TotalMs: 3000, SetupMs: 400, MaxGapMs: 200, Passed: true, AnswerStatus: "passed"},
		VoiceRecord{Region: "us-east4", Framework: "stream", Index: 1, QuestionID: "k02", TTFAMs: 1100, TotalMs: 3100, SetupMs: 410, MaxGapMs: 210, Passed: false, AnswerStatus: "asr_error", ASRError: "503"},
	})
	writeLines("rtc-us-east4.jsonl", []any{
		RTCRecord{Region: "us-east4", Framework: "livekit", Media: "setup", Error: "join deadline exceeded"},
	})

	old := os.Stdout
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	os.Stdout = w
	err = report([]string{"-dir", dir})
	w.Close()
	os.Stdout = old
	if err != nil {
		t.Fatalf("report: %v", err)
	}
	raw, _ := io.ReadAll(r)
	out := string(raw)
	for _, want := range []string{
		"1/1 (1 asr err)",
		"### RTC Setup Errors",
		"join deadline exceeded",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("report missing %q:\n%s", want, out)
		}
	}
}
