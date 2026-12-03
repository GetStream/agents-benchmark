package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"time"
)

// eveTarget talks to the eve channel's HTTP API: a session created empty, its NDJSON stream
// opened, then the question posted to it. The answer is the turn's content.delta records
// up to its turn.settled.
type eveTarget struct{ server string }

func (t *eveTarget) Name() string { return "eve" }

func (t *eveTarget) Ask(ctx context.Context, question string) Answer {
	var c clock
	began := time.Now()
	var session struct {
		SessionID string `json:"sessionId"`
	}
	if err := postJSON(ctx, t.server+"/eve/v1/session", map[string]any{}, &session); err != nil {
		return Answer{Setup: time.Since(began), Err: err}
	}
	defer func() {
		_ = postJSON(context.WithoutCancel(ctx), t.server+"/eve/v1/session/"+session.SessionID+"/end", map[string]any{}, nil)
	}()

	streamCtx, stop := context.WithCancel(ctx)
	defer stop()
	request, _ := http.NewRequestWithContext(streamCtx, http.MethodGet, t.server+"/eve/v1/session/"+session.SessionID+"/stream", nil)
	response, err := httpClient.Do(request)
	if err != nil {
		return Answer{Setup: time.Since(began), Err: err}
	}
	defer response.Body.Close()
	if response.StatusCode >= 300 {
		said, _ := io.ReadAll(response.Body)
		return Answer{Setup: time.Since(began), Err: fmt.Errorf("stream: %s: %s", response.Status, said)}
	}
	setup := time.Since(began)

	c.start()
	if err := postJSON(ctx, t.server+"/eve/v1/session/"+session.SessionID, map[string]any{"message": question}, nil); err != nil {
		return c.answer(setup, err)
	}
	err = lines(response, func(line string) (bool, error) {
		var record struct {
			Progress *eveFact  `json:"progress"`
			Facts    []eveFact `json:"facts"`
		}
		if json.Unmarshal([]byte(line), &record) != nil {
			return false, nil
		}
		if record.Progress != nil && record.Progress.Type == "content.delta" {
			c.text(record.Progress.Data.Delta)
		}
		for _, fact := range record.Facts {
			switch fact.Type {
			case "turn.settled":
				if fact.Data.Outcome != "completed" {
					return true, fmt.Errorf("turn %s: %s", fact.Data.Outcome, fact.Data.Error)
				}
				return true, nil
			case "session.ended":
				return true, fmt.Errorf("session ended: %s", fact.Data.Error)
			}
		}
		return false, nil
	})
	if err == nil && c.reply.Len() == 0 {
		err = errors.New("the stream ended with no answer")
	}
	return c.answer(setup, err)
}

type eveFact struct {
	Type string `json:"type"`
	Data struct {
		Delta   string          `json:"delta"`
		Outcome string          `json:"outcome"`
		Error   json.RawMessage `json:"error"`
	} `json:"data"`
}
