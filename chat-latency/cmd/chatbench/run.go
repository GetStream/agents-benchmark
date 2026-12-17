package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

// Record is one line of results.jsonl.
type Record struct {
	Framework  string    `json:"framework"`
	Region     string    `json:"region"`
	Seq        int       `json:"seq"`
	Warmup     bool      `json:"warmup"`
	QuestionID string    `json:"question_id"`
	Category   string    `json:"category"`
	At         time.Time `json:"at"`
	SetupMs    float64   `json:"setup_ms"`
	TTFTMs     float64   `json:"ttft_ms"`
	TotalMs    float64   `json:"total_ms"`
	Error      string    `json:"error,omitempty"`
	Passed     bool      `json:"passed"`
	Reply      string    `json:"reply"`
}

func ms(d time.Duration) float64 { return float64(d.Microseconds()) / 1000 }

// run sends config.run.requests questions to each framework, interleaved: request i goes
// to every framework before request i+1 goes to any, in an order rotated by i, so drift in
// the network or the model reaches all three alike.
func run(args []string) error {
	flags := flag.NewFlagSet("run", flag.ExitOnError)
	configPath := flags.String("config", "config.yaml", "chat-latency/config.yaml")
	questionsPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	host := flags.String("host", "", "the Nebius VM's address")
	region := flags.String("region", "", "where this client runs, recorded on every line")
	out := flags.String("out", "results.jsonl", "results file, appended to")
	only := flags.String("frameworks", "stream,langchain,eve", "comma-separated")
	requests := flags.Int("n", 0, "overrides run.requests")
	streamPort := flags.Int("stream-port", 0, "overrides ports.stream")
	streamURL := flags.String("stream-url", "", "full Stream router URL, overriding -host and -stream-port")
	evePort := flags.Int("eve-port", 0, "overrides ports.eve")
	_ = flags.Parse(args)
	if *region == "" || (*host == "" && (*streamURL == "" || *only != "stream")) {
		return fmt.Errorf("-host and -region are required (or -stream-url with -frameworks stream)")
	}

	config, err := loadConfig(*configPath)
	if err != nil {
		return err
	}
	if *streamPort > 0 {
		config.Ports.Stream = *streamPort
	}
	if *evePort > 0 {
		config.Ports.Eve = *evePort
	}
	questions, err := loadQuestions(*questionsPath, config.Run.Categories)
	if err != nil {
		return err
	}
	streamRouter := *streamURL
	if streamRouter == "" {
		streamRouter = fmt.Sprintf("http://%s:%d", *host, config.Ports.Stream)
	}
	all := map[string]Target{
		"stream":    &streamTarget{router: streamRouter, temperature: config.Model.Temperature, maxTokens: config.Model.MaxTokens},
		"langchain": &langchainTarget{server: fmt.Sprintf("http://%s:%d", *host, config.Ports.LangChain)},
		"eve":       &eveTarget{server: fmt.Sprintf("http://%s:%d", *host, config.Ports.Eve)},
	}
	var targets []Target
	for _, name := range strings.Split(*only, ",") {
		target, ok := all[name]
		if !ok {
			return fmt.Errorf("unknown framework %q", name)
		}
		targets = append(targets, target)
	}
	n := config.Run.Requests
	if *requests > 0 {
		n = *requests
	}

	file, err := os.OpenFile(*out, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer file.Close()
	encoder := json.NewEncoder(file)

	for seq := range n {
		question := questions[seq%len(questions)]
		for offset := range targets {
			target := targets[(seq+offset)%len(targets)]
			ctx, cancel := context.WithTimeout(context.Background(), time.Duration(config.Run.TimeoutSeconds)*time.Second)
			at := time.Now().UTC()
			answer := target.Ask(ctx, question.Question)
			cancel()
			record := Record{
				Framework: target.Name(), Region: *region, Seq: seq, Warmup: seq < config.Run.Warmup,
				QuestionID: question.ID, Category: question.Category, At: at,
				SetupMs: ms(answer.Setup), TTFTMs: ms(answer.TTFT), TotalMs: ms(answer.Total),
				Reply: answer.Reply,
			}
			if answer.Err != nil {
				record.Error = answer.Err.Error()
			} else {
				record.Passed = question.passed(answer.Reply)
			}
			if err := encoder.Encode(record); err != nil {
				return err
			}
			fmt.Printf("%s %-9s #%02d %s ttft=%6.0fms total=%6.0fms setup=%5.0fms passed=%t %s\n",
				*region, record.Framework, seq, question.ID, record.TTFTMs, record.TotalMs, record.SetupMs, record.Passed, record.Error)
		}
	}
	return nil
}

// direct is the model alone, from wherever it runs (the Nebius VM): the same system prompt
// and question as a streamed chat completion with no tools and no knowledge. It is what
// the network to the model host and the model itself cost before any framework.
func direct(args []string) error {
	flags := flag.NewFlagSet("direct", flag.ExitOnError)
	configPath := flags.String("config", "config.yaml", "chat-latency/config.yaml")
	questionsPath := flags.String("questions", "../shared/questions.yaml", "shared/questions.yaml")
	instructionsPath := flags.String("instructions", "agents/instructions.md", "the system prompt")
	region := flags.String("region", "nebius-vm", "where this runs")
	out := flags.String("out", "direct.jsonl", "results file, appended to")
	requests := flags.Int("n", 0, "overrides run.requests")
	_ = flags.Parse(args)

	config, err := loadConfig(*configPath)
	if err != nil {
		return err
	}
	questions, err := loadQuestions(*questionsPath, config.Run.Categories)
	if err != nil {
		return err
	}
	instructions, err := os.ReadFile(*instructionsPath)
	if err != nil {
		return err
	}
	key := os.Getenv(config.Model.APIKeyEnv)
	n := config.Run.Requests
	if *requests > 0 {
		n = *requests
	}
	file, err := os.OpenFile(*out, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer file.Close()
	encoder := json.NewEncoder(file)

	for seq := range n {
		question := questions[seq%len(questions)]
		ctx, cancel := context.WithTimeout(context.Background(), time.Duration(config.Run.TimeoutSeconds)*time.Second)
		at := time.Now().UTC()
		answer := completion(ctx, config, key, string(instructions), question.Question)
		cancel()
		record := Record{
			Framework: "model-direct", Region: *region, Seq: seq, Warmup: seq < config.Run.Warmup,
			QuestionID: question.ID, Category: question.Category, At: at,
			TTFTMs: ms(answer.TTFT), TotalMs: ms(answer.Total), Reply: answer.Reply,
		}
		if answer.Err != nil {
			record.Error = answer.Err.Error()
		}
		if err := encoder.Encode(record); err != nil {
			return err
		}
		fmt.Printf("%s direct #%02d %s ttft=%6.0fms total=%6.0fms %s\n", *region, seq, question.ID, record.TTFTMs, record.TotalMs, record.Error)
	}
	return nil
}

func completion(ctx context.Context, config Config, key, instructions, question string) Answer {
	var c clock
	body, _ := json.Marshal(map[string]any{
		"model": config.Model.Name, "stream": true,
		"temperature": config.Model.Temperature, "max_completion_tokens": config.Model.MaxTokens,
		"reasoning_effort": config.Model.Reasoning,
		"messages":         []map[string]string{{"role": "system", "content": instructions}, {"role": "user", "content": question}},
	})
	request, _ := http.NewRequestWithContext(ctx, http.MethodPost, strings.TrimRight(config.Model.BaseURL, "/")+"/chat/completions", bytes.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set("Authorization", "Bearer "+key)
	c.start()
	response, err := httpClient.Do(request)
	if err != nil {
		return c.answer(0, err)
	}
	defer response.Body.Close()
	if response.StatusCode >= 300 {
		said, _ := io.ReadAll(response.Body)
		return c.answer(0, fmt.Errorf("%s: %s", response.Status, said))
	}
	err = lines(response, func(line string) (bool, error) {
		data, ok := strings.CutPrefix(line, "data: ")
		if !ok {
			return false, nil
		}
		if data == "[DONE]" {
			return true, nil
		}
		var chunk struct {
			Choices []struct {
				Delta struct {
					Content string `json:"content"`
				} `json:"delta"`
			} `json:"choices"`
		}
		if json.Unmarshal([]byte(data), &chunk) == nil && len(chunk.Choices) > 0 {
			c.text(chunk.Choices[0].Delta.Content)
		}
		return false, nil
	})
	return c.answer(0, err)
}

// RTT is the network round trip from a client to the VM: TCP connects to each framework's
// port (one round trip each, no application work) and a cheap HTTP GET on each.
type RTT struct {
	Region string               `json:"region"`
	Host   string               `json:"host"`
	At     time.Time            `json:"at"`
	TCPMs  map[string][]float64 `json:"tcp_connect_ms"`
	HTTPMs map[string][]float64 `json:"http_get_ms"`
}

func rtt(args []string) error {
	flags := flag.NewFlagSet("rtt", flag.ExitOnError)
	configPath := flags.String("config", "config.yaml", "chat-latency/config.yaml")
	host := flags.String("host", "", "the Nebius VM's address")
	streamURL := flags.String("stream-url", "", "full Stream router URL to probe instead of -host")
	region := flags.String("region", "", "where this client runs")
	out := flags.String("out", "rtt.json", "results file, appended to")
	_ = flags.Parse(args)
	config, err := loadConfig(*configPath)
	if err != nil {
		return err
	}
	type probeSpec struct {
		address string
		url     string
	}
	probes := map[string]probeSpec{}
	if *streamURL != "" && *host == "" {
		parsed, err := url.Parse(*streamURL)
		if err != nil {
			return err
		}
		port := parsed.Port()
		if port == "" {
			if parsed.Scheme == "https" {
				port = "443"
			} else {
				port = "80"
			}
		}
		probes["stream"] = probeSpec{
			address: net.JoinHostPort(parsed.Hostname(), port),
			url:     strings.TrimRight(*streamURL, "/") + "/health",
		}
	} else {
		probes["stream"] = probeSpec{
			address: net.JoinHostPort(*host, fmt.Sprint(config.Ports.Stream)),
			url:     "http://" + net.JoinHostPort(*host, fmt.Sprint(config.Ports.Stream)) + "/health",
		}
		probes["langchain"] = probeSpec{
			address: net.JoinHostPort(*host, fmt.Sprint(config.Ports.LangChain)),
			url:     "http://" + net.JoinHostPort(*host, fmt.Sprint(config.Ports.LangChain)) + "/ok",
		}
		probes["eve"] = probeSpec{
			address: net.JoinHostPort(*host, fmt.Sprint(config.Ports.Eve)),
			url:     "http://" + net.JoinHostPort(*host, fmt.Sprint(config.Ports.Eve)) + "/eve/v1/health",
		}
	}
	recordedHost := *host
	if recordedHost == "" {
		recordedHost = *streamURL
	}
	result := RTT{Region: *region, Host: recordedHost, At: time.Now().UTC(), TCPMs: map[string][]float64{}, HTTPMs: map[string][]float64{}}
	for range config.Run.RTTProbes {
		for name, probe := range probes {
			began := time.Now()
			connection, err := net.DialTimeout("tcp", probe.address, 5*time.Second)
			if err != nil {
				return err
			}
			result.TCPMs[name] = append(result.TCPMs[name], ms(time.Since(began)))
			_ = connection.Close()

			began = time.Now()
			response, err := httpClient.Get(probe.url)
			if err != nil {
				return err
			}
			_, _ = io.Copy(io.Discard, response.Body)
			_ = response.Body.Close()
			result.HTTPMs[name] = append(result.HTTPMs[name], ms(time.Since(began)))
		}
		time.Sleep(100 * time.Millisecond)
	}
	file, err := os.OpenFile(*out, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer file.Close()
	for name := range probes {
		fmt.Printf("%s %-9s tcp p50=%.1fms http p50=%.1fms\n", *region, name, percentile(result.TCPMs[name], 50), percentile(result.HTTPMs[name], 50))
	}
	return json.NewEncoder(file).Encode(result)
}
