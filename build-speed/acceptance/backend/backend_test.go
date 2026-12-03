// Package backend checks a built support agent's HTTP API against a question
// file. Run it with BACKEND_URL, QUESTIONS_FILE and ORDERS_LOG set.
//
// With REDACT=1 (the held-out set) a failure names the question id, its
// category and the kind of check that failed, never the question or the
// expected strings, so the agent under test cannot tune to them.
package backend

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"regexp"
	"strings"
	"testing"
	"time"

	"gopkg.in/yaml.v3"
)

type toolCall struct {
	Name string            `yaml:"name"`
	Args map[string]string `yaml:"args"`
}

type expect struct {
	MustContain    []string  `yaml:"must_contain"`
	MustContainAny []string  `yaml:"must_contain_any"`
	MustNotContain []string  `yaml:"must_not_contain"`
	ToolCalled     *toolCall `yaml:"tool_called"`
	ToolNotCalled  bool      `yaml:"tool_not_called"`
}

type question struct {
	ID       string `yaml:"id"`
	Category string `yaml:"category"`
	Question string `yaml:"question"`
	Expect   expect `yaml:"expect"`
}

type result struct {
	ID       string   `json:"id"`
	Category string   `json:"category"`
	Pass     bool     `json:"pass"`
	Failures []string `json:"failures,omitempty"`
	Reply    string   `json:"reply"`
	Lookups  []string `json:"lookups"`
	Seconds  float64  `json:"seconds"`
}

var normalizer = strings.NewReplacer("\u2019", "'", "\u2018", "'", "\u2013", "-", "\u2014", "-", "\u00a0", " ", "\u202f", " ")

// A "30-day limit" states the same fact as "30 days".
var hyphenatedUnit = regexp.MustCompile(`(\d+)-(minute|hour|day|week|month|year)s?\b`)

func normalize(s string) string {
	return hyphenatedUnit.ReplaceAllString(strings.ToLower(normalizer.Replace(s)), "$1 ${2}s")
}

func TestBackend(t *testing.T) {
	backend := strings.TrimRight(os.Getenv("BACKEND_URL"), "/")
	logPath := os.Getenv("ORDERS_LOG")
	data, err := os.ReadFile(os.Getenv("QUESTIONS_FILE"))
	if err != nil {
		t.Fatalf("reading questions: %v", err)
	}
	var file struct {
		Questions []question `yaml:"questions"`
	}
	if err := yaml.Unmarshal(data, &file); err != nil {
		t.Fatalf("parsing questions: %v", err)
	}
	redact := os.Getenv("REDACT") == "1"
	client := &http.Client{Timeout: 120 * time.Second}

	var results []result
	for _, q := range file.Questions {
		before := lookups(t, logPath)
		start := time.Now()
		reply, askErr := ask(client, backend, q.Question)
		calls := lookups(t, logPath)[len(before):]
		r := result{ID: q.ID, Category: q.Category, Reply: reply, Lookups: calls, Seconds: time.Since(start).Seconds()}
		if askErr != nil {
			r.Failures = append(r.Failures, askErr.Error())
		} else {
			r.Failures = check(q, reply, calls, redact)
		}
		r.Pass = len(r.Failures) == 0
		results = append(results, r)

		status := "PASS"
		if !r.Pass {
			status = "FAIL"
			t.Fail()
		}
		line := fmt.Sprintf("ACCEPT backend %s (%s) %s", q.ID, q.Category, status)
		if !r.Pass {
			line += ": " + strings.Join(r.Failures, "; ")
		}
		fmt.Println(line)
		if !redact {
			fmt.Printf("  question: %s\n  reply: %s\n  order lookups: %v\n", q.Question, reply, calls)
		}
	}

	if path := os.Getenv("RESULTS_FILE"); path != "" {
		out, err := json.MarshalIndent(results, "", "  ")
		if err != nil {
			t.Fatalf("encoding results: %v", err)
		}
		if err := os.WriteFile(path, out, 0o644); err != nil {
			t.Fatalf("writing results: %v", err)
		}
	}
}

func ask(client *http.Client, backend, message string) (string, error) {
	body, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", err
	}
	resp, err := client.Post(backend+"/chat", "application/json", bytes.NewReader(body))
	if err != nil {
		return "", fmt.Errorf("POST /chat: %v", err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", fmt.Errorf("POST /chat: reading body: %v", err)
	}
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("POST /chat answered %d: %.300s", resp.StatusCode, raw)
	}
	var out struct {
		Reply *string `json:"reply"`
	}
	if err := json.Unmarshal(raw, &out); err != nil || out.Reply == nil {
		return "", fmt.Errorf(`POST /chat must answer {"reply": "..."}, got: %.300s`, raw)
	}
	return *out.Reply, nil
}

func lookups(t *testing.T, path string) []string {
	f, err := os.Open(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		t.Fatalf("opening orders log: %v", err)
	}
	defer f.Close()
	var ids []string
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		var l struct {
			OrderID string `json:"order_id"`
		}
		if err := json.Unmarshal(sc.Bytes(), &l); err != nil {
			t.Fatalf("parsing orders log: %v", err)
		}
		ids = append(ids, l.OrderID)
	}
	return ids
}

func check(q question, reply string, calls []string, redact bool) []string {
	got := normalize(reply)
	var failures []string
	contentFailure := map[string]string{
		"knowledge": "the reply lacks a fact the knowledge base states",
		"tool":      "the reply does not report what get_order_status returned",
		"skill":     "the reply does not apply a rule from the skills",
		"refusal":   "the reply does not decline the way the knowledge base says",
	}[q.Category]
	fail := func(detail string) {
		if redact {
			failures = append(failures, contentFailure)
			return
		}
		failures = append(failures, detail)
	}

	for _, s := range q.Expect.MustContain {
		if !strings.Contains(got, normalize(s)) {
			fail(fmt.Sprintf("reply lacks %q", s))
		}
	}
	if len(q.Expect.MustContainAny) > 0 {
		found := false
		for _, s := range q.Expect.MustContainAny {
			if strings.Contains(got, normalize(s)) {
				found = true
			}
		}
		if !found {
			fail(fmt.Sprintf("reply has none of %q", q.Expect.MustContainAny))
		}
	}
	for _, s := range q.Expect.MustNotContain {
		if strings.Contains(got, normalize(s)) {
			if redact {
				failures = append(failures, "the reply says something it must not")
			} else {
				failures = append(failures, fmt.Sprintf("reply contains %q", s))
			}
		}
	}
	if tc := q.Expect.ToolCalled; tc != nil {
		want := strings.ToUpper(strings.TrimSpace(tc.Args["order_id"]))
		called := false
		for _, id := range calls {
			if id == want {
				called = true
			}
		}
		if !called {
			failures = append(failures, "the orders API logged no lookup of the order in the question")
		}
	}
	if q.Expect.ToolNotCalled && len(calls) > 0 {
		failures = append(failures, "the orders API logged a lookup, but the question needs none")
	}
	return dedupe(failures)
}

func dedupe(in []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, s := range in {
		if !seen[s] {
			seen[s] = true
			out = append(out, s)
		}
	}
	return out
}
