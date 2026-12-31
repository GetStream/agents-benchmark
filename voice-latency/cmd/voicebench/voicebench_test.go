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
)

func TestVP8EmbeddedKeyframesDecodeToDistinctLuma(t *testing.T) {
	if len(vp8DarkFrame) < 12000 {
		t.Errorf("expected realistic multi-packet dark VP8 frame >= 12000 bytes, got %d", len(vp8DarkFrame))
	}
	if len(vp8BrightFrame) < 12000 {
		t.Errorf("expected realistic multi-packet bright VP8 frame >= 12000 bytes, got %d", len(vp8BrightFrame))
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
		"| Scope | Paired N |",
		"RTC Connection Setup (Independent Interleaved Join + Subscribe Trials)",
		"Local decode",
		"Est. 1-way net avg",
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
	medDiff, medLo, medHi := bootstrapPairedDiffCI(rng, pairs, func(v []float64) float64 { return percentile(v, 50) })
	if medDiff != 250 || medLo != 250 || medHi != 250 {
		t.Errorf("median paired bootstrap: got diff=%v [%v, %v], want 250 [250, 250]", medDiff, medLo, medHi)
	}
	avgDiff, avgLo, avgHi := bootstrapPairedDiffCI(rng, pairs, mean)
	if avgDiff != 250 || avgLo != 250 || avgHi != 250 {
		t.Errorf("mean paired bootstrap: got diff=%v [%v, %v], want 250 [250, 250]", avgDiff, avgLo, avgHi)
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
	regions, byRegion, pooled := matchVoicePairs(recs)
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
