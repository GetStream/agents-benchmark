package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/acceleration"
	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
)

// streamAgent is the agent's name on the router, as agents/stream/agent/agent.yaml says.
const streamAgent = "kitebase-support"

// streamCustomer is who the router bills; it runs with ROUTER_AUTH_MODE=noauth.
const streamCustomer = "chatbench"

// streamModel is the custom model's name, which agent.yaml names as custom/kitebase.
const streamModel = "kitebase"

// streamSetup registers the Nebius model on the router and syncs the agent directory to it,
// which fills the agent's knowledge base from agents/stream/agent/knowledge.
func streamSetup(args []string) error {
	flags := flag.NewFlagSet("stream-setup", flag.ExitOnError)
	configPath := flags.String("config", "config.yaml", "chat-latency/config.yaml")
	router := flags.String("router", "http://localhost:8080", "router URL")
	dir := flags.String("agent", "agents/stream/agent", "the agent directory")
	baseURL := flags.String("base-url", "", "overrides model.base_url, for a smoke test against another host")
	model := flags.String("model", "", "overrides model.name")
	keyEnv := flags.String("key-env", "", "overrides model.api_key_env")
	_ = flags.Parse(args)

	config, err := loadConfig(*configPath)
	if err != nil {
		return err
	}
	base, name, env := or(*baseURL, config.Model.BaseURL), or(*model, config.Model.Name), or(*keyEnv, config.Model.APIKeyEnv)
	key := os.Getenv(env)
	if key == "" {
		return fmt.Errorf("%s is empty", env)
	}
	if err := registerModel(*router, base, name, key); err != nil {
		return err
	}

	ctx := context.Background()
	agent, err := agents.New(agents.Options{
		Name: streamAgent,
		Dir:  *dir,
		LLM:  stream.Accelerated(stream.Config{Agent: streamAgent, Backend: streamBackend(*router)}),
	})
	if err != nil {
		return err
	}
	stored, err := agent.Sync(ctx)
	if err != nil {
		return err
	}
	fmt.Printf("synced %s (config %s) with model custom/%s = %s at %s\n", streamAgent, stored.Id, streamModel, name, base)
	return nil
}

// registerModel creates the custom model, or updates it when it already exists.
func registerModel(router, baseURL, model, key string) error {
	body, _ := json.Marshal(map[string]any{
		"name": streamModel, "base_url": baseURL, "model": model, "api_key": key,
		"retention": "none", "trains_on_data": "no",
	})
	request, _ := http.NewRequest(http.MethodPost, router+"/v1/agents/models", bytes.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set(stream.CustomerHeader, streamCustomer)
	response, err := httpClient.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	said, _ := io.ReadAll(response.Body)
	if response.StatusCode == http.StatusConflict {
		return updateModel(router, body)
	}
	if response.StatusCode >= 300 {
		return fmt.Errorf("registering the model: %s: %s", response.Status, said)
	}
	return nil
}

func updateModel(router string, body []byte) error {
	request, _ := http.NewRequest(http.MethodGet, router+"/v1/agents/models?limit=200", nil)
	request.Header.Set(stream.CustomerHeader, streamCustomer)
	response, err := httpClient.Do(request)
	if err != nil {
		return err
	}
	var page struct {
		Models []struct {
			ID   string `json:"id"`
			Name string `json:"name"`
		} `json:"items"`
	}
	err = json.NewDecoder(response.Body).Decode(&page)
	response.Body.Close()
	if err != nil {
		return err
	}
	id := ""
	for _, model := range page.Models {
		if model.Name == streamModel {
			id = model.ID
		}
	}
	if id == "" {
		return fmt.Errorf("the router says %s exists but does not list it", streamModel)
	}

	request, _ = http.NewRequest(http.MethodPut, router+"/v1/agents/models/"+id, bytes.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set(stream.CustomerHeader, streamCustomer)
	response, err = httpClient.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	said, _ := io.ReadAll(response.Body)
	if response.StatusCode >= 300 {
		return fmt.Errorf("updating the model: %s: %s", response.Status, said)
	}
	return nil
}

func streamBackend(router string) stream.Backend {
	return stream.Backend{URL: router, CustomerID: streamCustomer}
}

// streamTarget talks to the router through the Go SDK, as an app would: a new text session
// per question, the question as a response, and the answer read off the session's socket.
//
// It sends no reply cap: the router's custom models send a cap as both max_tokens and
// max_completion_tokens, which OpenAI refuses together, so the router's default cap (2048)
// applies instead of model.max_tokens.
type streamTarget struct {
	router      string
	temperature float64
}

func (t *streamTarget) Name() string { return "stream" }

func (t *streamTarget) Ask(ctx context.Context, question string) Answer {
	var c clock
	began := time.Now()
	agent, err := agents.New(agents.Options{
		Name: streamAgent,
		LLM:  stream.Accelerated(stream.Config{Agent: streamAgent, Backend: streamBackend(t.router)}),
	})
	if err != nil {
		return Answer{Err: err}
	}
	temperature := t.temperature
	overwrites := &acceleration.ModelOverwrites{Temperature: &temperature}
	// Incognito: without Stream Chat credentials the router keeps no conversation, and
	// refuses a session that asks it to.
	session, err := agent.Chat(ctx, agents.SessionOptions{Incognito: true, ModelOverwrites: overwrites})
	if err != nil {
		return Answer{Setup: time.Since(began), Err: err}
	}
	defer session.Close(context.WithoutCancel(ctx))
	setup := time.Since(began)

	c.start()
	if _, err := session.Responses.Create(ctx, question); err != nil {
		return c.answer(setup, err)
	}
	for {
		select {
		case <-ctx.Done():
			return c.answer(setup, ctx.Err())
		case event, open := <-session.Events():
			if !open {
				return c.answer(setup, errors.New("the session's events ended before the answer"))
			}
			switch event.Kind {
			case "response_delta":
				c.text(event.Text)
			case "responded":
				if !event.PendingWork {
					return c.answer(setup, nil)
				}
			case "error":
				return c.answer(setup, errors.New(event.Error))
			}
		}
	}
}

func or(value, fallback string) string {
	if value != "" {
		return value
	}
	return fallback
}
