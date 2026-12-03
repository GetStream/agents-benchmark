package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// langchainAssistant is the graph's id in agents/langchain/langgraph.json.
const langchainAssistant = "kitebase"

// langchainTarget talks to the LangGraph server's own API: a new thread per question, then
// a streamed run on it in messages mode, which sends each model token as it is written.
type langchainTarget struct{ server string }

func (t *langchainTarget) Name() string { return "langchain" }

func (t *langchainTarget) Ask(ctx context.Context, question string) Answer {
	var c clock
	began := time.Now()
	var thread struct {
		ThreadID string `json:"thread_id"`
	}
	if err := postJSON(ctx, t.server+"/threads", map[string]any{}, &thread); err != nil {
		return Answer{Setup: time.Since(began), Err: err}
	}
	setup := time.Since(began)

	body, _ := json.Marshal(map[string]any{
		"assistant_id": langchainAssistant,
		"input":        map[string]any{"messages": []map[string]string{{"role": "user", "content": question}}},
		"stream_mode":  []string{"messages-tuple"},
	})
	request, _ := http.NewRequestWithContext(ctx, http.MethodPost, t.server+"/threads/"+thread.ThreadID+"/runs/stream", bytes.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set("Accept", "text/event-stream")
	c.start()
	response, err := httpClient.Do(request)
	if err != nil {
		return c.answer(setup, err)
	}
	defer response.Body.Close()
	if response.StatusCode >= 300 {
		said, _ := io.ReadAll(response.Body)
		return c.answer(setup, fmt.Errorf("run: %s: %s", response.Status, said))
	}

	event := ""
	err = lines(response, func(line string) (bool, error) {
		switch {
		case strings.HasPrefix(line, "event: "):
			event = strings.TrimPrefix(line, "event: ")
		case strings.HasPrefix(line, "data: ") && event == "error":
			return true, fmt.Errorf("run failed: %s", strings.TrimPrefix(line, "data: "))
		case strings.HasPrefix(line, "data: ") && event == "messages":
			var tuple []json.RawMessage
			if err := json.Unmarshal([]byte(strings.TrimPrefix(line, "data: ")), &tuple); err != nil || len(tuple) == 0 {
				return false, nil
			}
			var chunk struct {
				Type    string          `json:"type"`
				Content json.RawMessage `json:"content"`
			}
			if json.Unmarshal(tuple[0], &chunk) == nil && strings.HasPrefix(chunk.Type, "AIMessage") {
				c.text(contentText(chunk.Content))
			}
		}
		return false, nil
	})
	return c.answer(setup, err)
}

// contentText reads a message's content, a string or a list of typed parts.
func contentText(raw json.RawMessage) string {
	var text string
	if json.Unmarshal(raw, &text) == nil {
		return text
	}
	var parts []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	}
	_ = json.Unmarshal(raw, &parts)
	var joined strings.Builder
	for _, part := range parts {
		if part.Type == "text" {
			joined.WriteString(part.Text)
		}
	}
	return joined.String()
}

func postJSON(ctx context.Context, url string, payload any, into any) error {
	body, _ := json.Marshal(payload)
	request, _ := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	response, err := httpClient.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	said, _ := io.ReadAll(response.Body)
	if response.StatusCode >= 300 {
		return fmt.Errorf("POST %s: %s: %s", url, response.Status, said)
	}
	if into == nil {
		return nil
	}
	return json.Unmarshal(said, into)
}
