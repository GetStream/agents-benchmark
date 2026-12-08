package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

const (
	sampleRate   = 48_000
	frameMs      = 20
	frameSamples = sampleRate * frameMs / 1000 // 960 samples per 20 ms frame
)

// frameRMS returns the root-mean-square amplitude of a 16-bit PCM frame.
func frameRMS(samples []int16) float64 {
	if len(samples) == 0 {
		return 0
	}
	var sum float64
	for _, s := range samples {
		v := float64(s)
		sum += v * v
	}
	return math.Sqrt(sum / float64(len(samples)))
}

// toneSamples generates a sine wave of length n samples at 48 kHz.
func toneSamples(n int, hz float64, amp float64) []int16 {
	out := make([]int16, n)
	for i := range out {
		t := float64(i) / float64(sampleRate)
		out[i] = int16(amp * math.Sin(2*math.Pi*hz*t))
	}
	return out
}

// readWAV reads a 16-bit mono PCM WAV file and resamples to 48 kHz if needed.
func readWAV(path string) ([]int16, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return decodeWAV(data)
}

func decodeWAV(data []byte) ([]int16, error) {
	if len(data) < 44 || string(data[0:4]) != "RIFF" || string(data[8:12]) != "WAVE" {
		return nil, fmt.Errorf("not a RIFF/WAVE file")
	}
	var rate uint32
	var channels, bits uint16
	var pcm []byte
	pos := 12
	for pos+8 <= len(data) {
		id := string(data[pos : pos+4])
		size := int(binary.LittleEndian.Uint32(data[pos+4 : pos+8]))
		pos += 8
		if pos+size > len(data) {
			size = len(data) - pos
		}
		switch id {
		case "fmt ":
			if size >= 16 {
				channels = binary.LittleEndian.Uint16(data[pos+2 : pos+4])
				rate = binary.LittleEndian.Uint32(data[pos+4 : pos+8])
				bits = binary.LittleEndian.Uint16(data[pos+14 : pos+16])
			}
		case "data":
			pcm = data[pos : pos+size]
		}
		pos += size
		if size%2 == 1 {
			pos++
		}
	}
	if len(pcm) == 0 || bits != 16 || channels == 0 || rate == 0 {
		return nil, fmt.Errorf("unsupported WAV format (rate=%d ch=%d bits=%d)", rate, channels, bits)
	}
	totalFrames := len(pcm) / (2 * int(channels))
	mono := make([]int16, totalFrames)
	for i := 0; i < totalFrames; i++ {
		var sum int32
		for c := 0; c < int(channels); c++ {
			off := (i*int(channels) + c) * 2
			sum += int32(int16(binary.LittleEndian.Uint16(pcm[off : off+2])))
		}
		mono[i] = int16(sum / int32(channels))
	}
	if rate == sampleRate {
		return mono, nil
	}
	return linearResample(mono, int(rate), sampleRate), nil
}

func linearResample(in []int16, fromRate, toRate int) []int16 {
	if fromRate == toRate || len(in) == 0 {
		return in
	}
	outLen := int(math.Round(float64(len(in)) * float64(toRate) / float64(fromRate)))
	out := make([]int16, outLen)
	ratio := float64(fromRate) / float64(toRate)
	for i := range out {
		src := float64(i) * ratio
		idx := int(src)
		frac := src - float64(idx)
		if idx >= len(in)-1 {
			out[i] = in[len(in)-1]
			continue
		}
		v := float64(in[idx])*(1-frac) + float64(in[idx+1])*frac
		out[i] = int16(math.Round(v))
	}
	return out
}

// encodeWAV writes 48 kHz mono 16-bit PCM into a RIFF/WAVE byte slice.
func encodeWAV(samples []int16, rate int) []byte {
	dataSize := len(samples) * 2
	buf := make([]byte, 44+dataSize)
	copy(buf[0:4], "RIFF")
	binary.LittleEndian.PutUint32(buf[4:8], uint32(36+dataSize))
	copy(buf[8:12], "WAVE")
	copy(buf[12:16], "fmt ")
	binary.LittleEndian.PutUint32(buf[16:20], 16)
	binary.LittleEndian.PutUint16(buf[20:22], 1) // PCM
	binary.LittleEndian.PutUint16(buf[22:24], 1) // mono
	binary.LittleEndian.PutUint32(buf[24:28], uint32(rate))
	binary.LittleEndian.PutUint32(buf[28:32], uint32(rate*2))
	binary.LittleEndian.PutUint16(buf[32:34], 2)
	binary.LittleEndian.PutUint16(buf[34:36], 16)
	copy(buf[36:40], "data")
	binary.LittleEndian.PutUint32(buf[40:44], uint32(dataSize))
	for i, s := range samples {
		binary.LittleEndian.PutUint16(buf[44+i*2:46+i*2], uint16(s))
	}
	return buf
}

// trimSilence strips leading and trailing silent 20 ms frames so the clip ends
// immediately after the last spoken word (accurate t_speech_end for TTFA).
func trimSilence(samples []int16, threshold float64) []int16 {
	numFrames := len(samples) / frameSamples
	if numFrames == 0 {
		return samples
	}
	first, last := -1, -1
	for i := 0; i < numFrames; i++ {
		f := samples[i*frameSamples : (i+1)*frameSamples]
		if frameRMS(f) >= threshold {
			if first == -1 {
				first = i
			}
			last = i
		}
	}
	if first == -1 {
		return samples
	}
	// Keep 1 frame (20 ms) of natural lead-in/tail decay so phonemes aren't clipped.
	if first > 0 {
		first--
	}
	if last < numFrames-1 {
		last++
	}
	return samples[first*frameSamples : (last+1)*frameSamples]
}

// prepAudio synthesizes one 48 kHz mono WAV per question using OpenAI TTS (tts-1, alloy),
// trims silence, and saves them to -out so every vendor and region streams identical speech.
func prepAudio(args []string) error {
	flags := flag.NewFlagSet("prep-audio", flag.ExitOnError)
	cfgPath := flags.String("config", "config.yaml", "config.yaml")
	qPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	outDir := flags.String("out", "audio", "output directory for WAV clips")
	voice := flags.String("voice", "alloy", "OpenAI TTS voice for caller clips")
	_ = flags.Parse(args)

	apiKey := os.Getenv("OPENAI_API_KEY")
	if apiKey == "" {
		return fmt.Errorf("OPENAI_API_KEY is required")
	}
	cfg, err := loadConfig(*cfgPath)
	if err != nil {
		return err
	}
	questions, err := loadQuestions(*qPath, cfg.Voice.Categories)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(*outDir, 0o755); err != nil {
		return err
	}

	client := &http.Client{Timeout: 60 * time.Second}
	for _, q := range questions {
		dst := filepath.Join(*outDir, q.ID+".wav")
		body, _ := json.Marshal(map[string]any{
			"model":           "tts-1",
			"voice":           *voice,
			"input":           q.Question,
			"response_format": "wav",
		})
		req, err := http.NewRequestWithContext(context.Background(), http.MethodPost,
			"https://api.openai.com/v1/audio/speech", bytes.NewReader(body))
		if err != nil {
			return err
		}
		req.Header.Set("Authorization", "Bearer "+apiKey)
		req.Header.Set("Content-Type", "application/json")
		resp, err := client.Do(req)
		if err != nil {
			return fmt.Errorf("%s: tts request: %w", q.ID, err)
		}
		raw, err := io.ReadAll(resp.Body)
		resp.Body.Close()
		if err != nil {
			return err
		}
		if resp.StatusCode != http.StatusOK {
			return fmt.Errorf("%s: openai tts %d: %s", q.ID, resp.StatusCode, string(raw))
		}
		pcm, err := decodeWAV(raw)
		if err != nil {
			return fmt.Errorf("%s: decode wav: %w", q.ID, err)
		}
		trimmed := trimSilence(pcm, 300)
		if err := os.WriteFile(dst, encodeWAV(trimmed, sampleRate), 0o644); err != nil {
			return err
		}
		durMs := float64(len(trimmed)) * 1000 / float64(sampleRate)
		fmt.Printf("wrote %s (%.0f ms, %d samples): %s\n", dst, durMs, len(trimmed), q.Question)
	}
	return nil
}

// transcribeWAV sends a recorded 48 kHz mono WAV to Deepgram Nova-3 offline (outside the
// timed latency window) so we can run the shared/questions.yaml answer sanity check.
func transcribeWAV(ctx context.Context, samples []int16, apiKey string) (string, error) {
	if apiKey == "" || len(samples) == 0 {
		return "", nil
	}
	wav := encodeWAV(samples, sampleRate)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost,
		"https://api.deepgram.com/v1/listen?model=nova-3&smart_format=true&language=en",
		bytes.NewReader(wav))
	if err != nil {
		return "", err
	}
	req.Header.Set("Authorization", "Token "+apiKey)
	req.Header.Set("Content-Type", "audio/wav")
	resp, err := (&http.Client{Timeout: 30 * time.Second}).Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", err
	}
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("deepgram %d: %s", resp.StatusCode, string(raw))
	}
	var parsed struct {
		Results struct {
			Channels []struct {
				Alternatives []struct {
					Transcript string `json:"transcript"`
				} `json:"alternatives"`
			} `json:"channels"`
		} `json:"results"`
	}
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", err
	}
	if len(parsed.Results.Channels) > 0 && len(parsed.Results.Channels[0].Alternatives) > 0 {
		return parsed.Results.Channels[0].Alternatives[0].Transcript, nil
	}
	return "", nil
}
