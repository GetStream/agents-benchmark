package main

import (
	"flag"
	"fmt"
	"os"
	"slices"
	"strings"

	"gopkg.in/yaml.v3"
)

// Config is chat-latency/config.yaml.
type Config struct {
	Model struct {
		BaseURL     string  `yaml:"base_url"`
		Name        string  `yaml:"name"`
		APIKeyEnv   string  `yaml:"api_key_env"`
		Temperature float64 `yaml:"temperature"`
		MaxTokens   int     `yaml:"max_tokens"`
		Reasoning   string  `yaml:"reasoning_effort"`
	} `yaml:"model"`
	Embedding struct {
		Name string `yaml:"name"`
		TopK int    `yaml:"top_k"`
	} `yaml:"embedding"`
	Ports struct {
		Stream    int `yaml:"stream"`
		LangChain int `yaml:"langchain"`
		Eve       int `yaml:"eve"`
	} `yaml:"ports"`
	Run struct {
		Requests       int      `yaml:"requests"`
		Warmup         int      `yaml:"warmup"`
		Categories     []string `yaml:"categories"`
		TimeoutSeconds int      `yaml:"timeout_seconds"`
		RTTProbes      int      `yaml:"rtt_probes"`
	} `yaml:"run"`
}

func loadConfig(path string) (Config, error) {
	var config Config
	raw, err := os.ReadFile(path)
	if err != nil {
		return config, err
	}
	if err := yaml.Unmarshal(raw, &config); err != nil {
		return config, fmt.Errorf("%s: %w", path, err)
	}
	return config, nil
}

// Question is one entry of shared/questions.yaml.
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
	var file struct {
		Questions []Question `yaml:"questions"`
	}
	if err := yaml.Unmarshal(raw, &file); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	var kept []Question
	for _, question := range file.Questions {
		if slices.Contains(categories, question.Category) {
			kept = append(kept, question)
		}
	}
	if len(kept) == 0 {
		return nil, fmt.Errorf("%s: no question in %v", path, categories)
	}
	return kept, nil
}

// normalizer folds the typographic forms a model writes into the ASCII ones the expectations
// use. build-speed/acceptance normalizes with the same replacements.
var normalizer = strings.NewReplacer("\u2019", "'", "\u2018", "'", "\u2013", "-", "\u2014", "-", "\u00a0", " ", "\u202f", " ")

func normalize(s string) string { return strings.ToLower(normalizer.Replace(s)) }

// passed checks a reply against the question's expectations, case-insensitively and with
// dashes, quotes and spaces normalized. It is a sanity check that a fast answer is also a
// real one, not the benchmark's metric.
func (q Question) passed(reply string) bool {
	reply = normalize(reply)
	for _, want := range q.Expect.MustContain {
		if !strings.Contains(reply, normalize(want)) {
			return false
		}
	}
	if len(q.Expect.MustContainAny) > 0 && !slices.ContainsFunc(q.Expect.MustContainAny, func(want string) bool {
		return strings.Contains(reply, normalize(want))
	}) {
		return false
	}
	return !slices.ContainsFunc(q.Expect.MustNotContain, func(banned string) bool {
		return strings.Contains(reply, normalize(banned))
	})
}

// printEnv writes the environment the LangGraph and eve agents read their model settings
// from, so config.yaml stays the one place they are set. The key is read from
// model.api_key_env.
func printEnv(args []string) error {
	flags := flag.NewFlagSet("env", flag.ExitOnError)
	configPath := flags.String("config", "config.yaml", "chat-latency/config.yaml")
	_ = flags.Parse(args)
	config, err := loadConfig(*configPath)
	if err != nil {
		return err
	}
	key := os.Getenv(config.Model.APIKeyEnv)
	if key == "" {
		return fmt.Errorf("%s is empty", config.Model.APIKeyEnv)
	}
	fmt.Printf("CHATBENCH_MODEL_BASE_URL=%s\n", config.Model.BaseURL)
	fmt.Printf("CHATBENCH_MODEL_API_KEY=%s\n", key)
	fmt.Printf("CHATBENCH_MODEL_NAME=%s\n", config.Model.Name)
	fmt.Printf("CHATBENCH_TEMPERATURE=%g\n", config.Model.Temperature)
	fmt.Printf("CHATBENCH_MAX_TOKENS=%d\n", config.Model.MaxTokens)
	fmt.Printf("CHATBENCH_REASONING_EFFORT=%s\n", config.Model.Reasoning)
	fmt.Printf("CHATBENCH_EMBEDDING_MODEL=%s\n", config.Embedding.Name)
	fmt.Printf("CHATBENCH_TOP_K=%d\n", config.Embedding.TopK)
	fmt.Println("LANGSMITH_TRACING=false")
	return nil
}
