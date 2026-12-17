package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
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

// streamSetup syncs the agent directory to the router, which fills the agent's knowledge
// base from agents/stream/agent/knowledge. agent.yaml names the model on the router's
// built-in OpenAI provider, which calls it with the router's own OPENAI_API_KEY.
func streamSetup(args []string) error {
	flags := flag.NewFlagSet("stream-setup", flag.ExitOnError)
	router := flags.String("router", "http://localhost:8080", "router URL")
	dir := flags.String("agent", "agents/stream/agent", "the agent directory")
	_ = flags.Parse(args)

	agent, err := agents.New(agents.Options{
		Name: streamAgent,
		Dir:  *dir,
		LLM:  stream.Accelerated(stream.Config{Agent: streamAgent, Backend: streamBackend(*router)}),
	})
	if err != nil {
		return err
	}
	stored, err := agent.Sync(context.Background())
	if err != nil {
		return err
	}
	fmt.Printf("synced %s (config %s)\n", streamAgent, stored.Id)
	return nil
}

func streamBackend(router string) stream.Backend {
	if os.Getenv(stream.APIKeyEnv) != "" {
		return stream.Backend{URL: router}
	}
	return stream.Backend{URL: router, CustomerID: streamCustomer}
}

// streamTarget talks to the router through the Go SDK, as an app would: a new text session
// per question, the question as a response, and the answer read off the session's socket.
type streamTarget struct {
	router      string
	temperature float64
	maxTokens   int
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
	temperature, maxTokens := t.temperature, t.maxTokens
	overwrites := &acceleration.ModelOverwrites{Temperature: &temperature, MaxOutputTokens: &maxTokens}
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
