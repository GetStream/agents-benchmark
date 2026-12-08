package main

import (
	"testing"
)

func TestVP8EmbeddedKeyframesDecodeToDistinctLuma(t *testing.T) {
	r := newVP8Reassembler()
	dark, err := r.decodeLuma(vp8DarkFrame)
	if err != nil {
		t.Fatalf("decode dark keyframe: %v", err)
	}
	bright, err := r.decodeLuma(vp8BrightFrame)
	if err != nil {
		t.Fatalf("decode bright keyframe: %v", err)
	}
	if dark >= 128 {
		t.Errorf("expected dark luma < 128, got %d", dark)
	}
	if bright < 128 {
		t.Errorf("expected bright luma >= 128, got %d", bright)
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
