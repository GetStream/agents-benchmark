package main

import (
	"fmt"
	"os"
	"slices"
	"strings"

	"gopkg.in/yaml.v3"
)

// Config mirrors config.yaml: one shared spec for both vendors.
type Config struct {
	Pipeline struct {
		STT                    string   `yaml:"stt"`
		LLM                    string   `yaml:"llm"`
		TTS                    string   `yaml:"tts"`
		Voice                  string   `yaml:"voice"`
		Temperature            *float64 `yaml:"temperature"`
		MaxTokens              int      `yaml:"max_tokens"`
		ReasoningEffort        string   `yaml:"reasoning_effort"`
		EagerEOTThreshold      float64  `yaml:"eager_eot_threshold"`
		MinEndpointingDelayMs  int      `yaml:"min_endpointing_delay_ms"`
		PreemptiveGeneration   bool     `yaml:"preemptive_generation"`
		TTSBufferCharThreshold int      `yaml:"tts_buffer_char_threshold"`
		TTSMaxBufferDelayMs    int      `yaml:"tts_max_buffer_delay_ms"`
		OpenAIAPI              string   `yaml:"openai_api"`
	} `yaml:"pipeline"`
	Ports struct {
		Stream int `yaml:"stream"`
	} `yaml:"ports"`
	Voice struct {
		Calls               int      `yaml:"calls"`
		Warmup              int      `yaml:"warmup"`
		Categories          []string `yaml:"categories"`
		JoinTimeoutSeconds  int      `yaml:"join_timeout_seconds"`
		ReplyTimeoutSeconds int      `yaml:"reply_timeout_seconds"`
		SpeechThreshold     float64  `yaml:"speech_threshold"`
		OnsetFrames         int      `yaml:"onset_frames"`
		QuietEndMs          int      `yaml:"quiet_end_ms"`
		PreSpeechSilenceMs  int      `yaml:"pre_speech_silence_ms"`
		PostReplySilenceMs  int      `yaml:"post_reply_silence_ms"`
	} `yaml:"voice"`
	RTC struct {
		Probes             int     `yaml:"probes"`
		Warmup             int     `yaml:"warmup"`
		ProbeIntervalMs    int     `yaml:"probe_interval_ms"`
		ProbeTimeoutMs     int     `yaml:"probe_timeout_ms"`
		JoinTrials         int     `yaml:"join_trials"`
		JoinWarmup         int     `yaml:"join_warmup"`
		AudioPulseMs       int     `yaml:"audio_pulse_ms"`
		AudioThreshold     float64 `yaml:"audio_threshold"`
		VideoFPS           int     `yaml:"video_fps"`
		VideoLumaThreshold uint8   `yaml:"video_luma_threshold"`
	} `yaml:"rtc"`
}

func loadConfig(path string) (Config, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return Config{}, err
	}
	var cfg Config
	if err := yaml.Unmarshal(raw, &cfg); err != nil {
		return Config{}, fmt.Errorf("%s: %w", path, err)
	}
	return cfg, nil
}

// Question is one held-out question from shared/questions.yaml.
type Question struct {
	ID       string `yaml:"id"`
	Category string `yaml:"category"`
	Question string `yaml:"question"`
	Expect   struct {
		MustContain    []string `yaml:"must_contain"`
		MustContainAny []string `yaml:"must_contain_any"`
		MustNotContain []string `yaml:"must_not_contain"`
	} `yaml:"expect"`
}

func loadQuestions(path string, categories []string) ([]Question, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var doc struct {
		Questions []Question `yaml:"questions"`
	}
	if err := yaml.Unmarshal(raw, &doc); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	var filtered []Question
	for _, q := range doc.Questions {
		if len(categories) == 0 || slices.Contains(categories, q.Category) {
			filtered = append(filtered, q)
		}
	}
	if len(filtered) == 0 {
		return nil, fmt.Errorf("%s: no questions in categories %v", path, categories)
	}
	return filtered, nil
}

// passed checks spoken/transcribed reply text with punctuation, dash, and number normalization
// suited to ASR output (e.g. "$15" or "15 dollars", "2 GB" or "2 gigabytes").
func (q Question) passed(reply string) bool {
	got := normalizeAnswer(reply)
	if got == "" {
		return false
	}
	for _, needle := range q.Expect.MustContain {
		if !containsAnswer(got, needle) {
			return false
		}
	}
	if len(q.Expect.MustContainAny) > 0 {
		matched := false
		for _, needle := range q.Expect.MustContainAny {
			if containsAnswer(got, needle) {
				matched = true
				break
			}
		}
		if !matched {
			return false
		}
	}
	for _, forbidden := range q.Expect.MustNotContain {
		if containsAnswer(got, forbidden) {
			return false
		}
	}
	return true
}

func containsAnswer(haystack, needle string) bool {
	n := normalizeAnswer(needle)
	if strings.Contains(haystack, n) {
		return true
	}
	// Spoken ASR may transcribe "$15" as "15 dollars", "2 GB" as "2 gigabytes", "30 days" as "thirty days".
	for _, alt := range spokenVariants(n) {
		if strings.Contains(haystack, alt) {
			return true
		}
	}
	return false
}

func spokenVariants(s string) []string {
	var out []string
	if strings.HasPrefix(s, "$") {
		num := strings.TrimPrefix(s, "$")
		out = append(out, num+" dollars", num+" dollar")
	}
	if strings.HasSuffix(s, " gb") {
		num := strings.TrimSuffix(s, " gb")
		out = append(out, num+" gigabyte", num+" gigabytes")
		if num == "2" {
			out = append(out, "two gigabyte", "two gigabytes")
		}
	}
	if s == "100" {
		out = append(out, "one hundred", "a hundred")
	}
	if s == "2 business days" {
		out = append(out, "two business days")
	}
	if s == "30 days" {
		out = append(out, "thirty days")
	}
	if s == "2 years" {
		out = append(out, "two years")
	}
	if s == "2-year" {
		out = append(out, "two-year", "two year")
	}
	return out
}

func normalizeAnswer(s string) string {
	r := strings.NewReplacer(
		"\u2013", "-", "\u2014", "-", "\u2212", "-", "\u2011", "-",
		"\u2018", "'", "\u2019", "'", "\u201c", `"`, "\u201d", `"`,
		"\u00a0", " ",
	)
	s = strings.ToLower(r.Replace(s))
	return strings.Join(strings.Fields(s), " ")
}
