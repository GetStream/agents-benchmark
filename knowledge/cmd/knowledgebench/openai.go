package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

const (
	defaultEmbedModel = "text-embedding-3-small"
	defaultChatModel  = "gpt-6-luna"
	embedBatchSize    = 64
)

type OpenAIClient struct {
	apiKey string
	client *http.Client
}

func NewOpenAIClient(apiKey string) (*OpenAIClient, error) {
	if strings.TrimSpace(apiKey) == "" {
		return nil, errors.New("OPENAI_API_KEY is required")
	}
	return &OpenAIClient{
		apiKey: apiKey,
		client: &http.Client{Timeout: 90 * time.Second},
	}, nil
}

// EmbedBatch embeds texts in batches using text-embedding-3-small, returning vectors and total tokens.
func (c *OpenAIClient) EmbedBatch(ctx context.Context, model string, texts []string) ([][]float32, int, float64, error) {
	if model == "" {
		model = defaultEmbedModel
	}
	all := make([][]float32, 0, len(texts))
	totalTokens := 0
	startAll := time.Now()

	for start := 0; start < len(texts); start += embedBatchSize {
		end := min(start+embedBatchSize, len(texts))
		body := map[string]any{
			"model": model,
			"input": texts[start:end],
		}
		var resp struct {
			Data []struct {
				Index     int       `json:"index"`
				Embedding []float32 `json:"embedding"`
			} `json:"data"`
			Usage struct {
				PromptTokens int `json:"prompt_tokens"`
			} `json:"usage"`
		}
		if err := c.post(ctx, "/v1/embeddings", body, &resp); err != nil {
			return nil, totalTokens, 0, err
		}
		batch := make([][]float32, end-start)
		for _, item := range resp.Data {
			batch[item.Index] = item.Embedding
		}
		all = append(all, batch...)
		totalTokens += resp.Usage.PromptTokens
	}
	return all, totalTokens, float64(time.Since(startAll).Microseconds()) / 1000.0, nil
}

// EmbedOne embeds a single query and measures round-trip latency and token usage.
func (c *OpenAIClient) EmbedOne(ctx context.Context, model, text string) ([]float32, int, float64, error) {
	vecs, tokens, ms, err := c.EmbedBatch(ctx, model, []string{text})
	if err != nil {
		return nil, 0, ms, err
	}
	return vecs[0], tokens, ms, nil
}

// LookupFunc executes one agent lookup(query) call and returns passages + timing.
type LookupFunc func(ctx context.Context, query string) (QueryResult, float64, error)

// AgentTurnResult records the complete trace of one end-to-end RAG turn.
type AgentTurnResult struct {
	Reply             string      `json:"reply"`
	LookupQueries     []string    `json:"lookup_queries"`
	RetrievedDocs     []ScoredDoc `json:"-"`
	LookupCount       int         `json:"lookup_count"`
	TotalMs           float64     `json:"total_ms"`
	RetrievalMs       float64     `json:"retrieval_ms"`
	PromptTokens      int         `json:"prompt_tokens"`
	CompletionTokens  int         `json:"completion_tokens"`
	BytesQueriedTotal int64       `json:"bytes_queried_total"`
}

const agentSystemPrompt = `You are a customer support assistant for Kitebase.
Always call the lookup tool to check Kitebase's documentation before answering any question about Kitebase products, plans, billing, API, security, hardware, or policies.
Base your answer strictly on what the knowledge base returns. Be concise, accurate, and include exact numbers, error codes, or policy rules from the passages.
If the knowledge base does not cover the question, clearly say that Kitebase's documentation does not cover it rather than guessing or inventing details.`

var lookupToolDef = []map[string]any{
	{
		"type": "function",
		"function": map[string]any{
			"name": "lookup",
			"description": "Search the agent's knowledge base for authoritative documents, reference material, and answers. " +
				"Use it whenever a question is not already answered by your instructions, rather than guessing or saying you cannot help.",
			"parameters": map[string]any{
				"type": "object",
				"properties": map[string]any{
					"query": map[string]any{
						"type":        "string",
						"description": "Keywords or a concise question describing what to look up, preserving specific names, codes, and terms from the request.",
					},
				},
				"required": []string{"query"},
			},
		},
	},
}

// RunAgentTurn executes a real tool-calling RAG turn matching Stream's lookup tool and knowledge.Prompt.
func (c *OpenAIClient) RunAgentTurn(ctx context.Context, model, userQuestion string, lookup LookupFunc) (AgentTurnResult, error) {
	if model == "" {
		model = defaultChatModel
	}
	messages := []map[string]any{
		{"role": "system", "content": agentSystemPrompt},
		{"role": "user", "content": userQuestion},
	}

	var result AgentTurnResult
	seenDoc := map[string]bool{}
	startAll := time.Now()

	for step := 0; step < 4; step++ {
		reqBody := map[string]any{
			"model":                 model,
			"messages":              messages,
			"tools":                 lookupToolDef,
			"temperature":           0,
			"max_completion_tokens": 512,
			"reasoning_effort":      "none",
		}
		if step == 3 {
			// Force final text response after 3 lookup rounds.
			reqBody["tool_choice"] = "none"
		}

		var resp struct {
			Choices []struct {
				Message struct {
					Role      string `json:"role"`
					Content   string `json:"content"`
					ToolCalls []struct {
						ID       string `json:"id"`
						Type     string `json:"type"`
						Function struct {
							Name      string `json:"name"`
							Arguments string `json:"arguments"`
						} `json:"function"`
					} `json:"tool_calls"`
				} `json:"message"`
			} `json:"choices"`
			Usage struct {
				PromptTokens     int `json:"prompt_tokens"`
				CompletionTokens int `json:"completion_tokens"`
			} `json:"usage"`
		}

		if err := c.post(ctx, "/v1/chat/completions", reqBody, &resp); err != nil {
			return result, err
		}
		result.PromptTokens += resp.Usage.PromptTokens
		result.CompletionTokens += resp.Usage.CompletionTokens

		if len(resp.Choices) == 0 {
			return result, errors.New("openai returned zero choices")
		}
		msg := resp.Choices[0].Message
		if len(msg.ToolCalls) == 0 {
			result.Reply = strings.TrimSpace(msg.Content)
			result.TotalMs = float64(time.Since(startAll).Microseconds()) / 1000.0
			return result, nil
		}

		// Append assistant message with tool_calls.
		assistantMsg := map[string]any{
			"role":       "assistant",
			"tool_calls": msg.ToolCalls,
		}
		if msg.Content != "" {
			assistantMsg["content"] = msg.Content
		}
		messages = append(messages, assistantMsg)

		for _, tc := range msg.ToolCalls {
			var args struct {
				Query string `json:"query"`
			}
			_ = json.Unmarshal([]byte(tc.Function.Arguments), &args)
			q := strings.TrimSpace(args.Query)
			result.LookupQueries = append(result.LookupQueries, q)
			result.LookupCount++

			var toolOutput string
			if q == "" {
				toolOutput = "A lookup needs a non-empty query."
			} else {
				qr, embedMs, err := lookup(ctx, q)
				if err != nil {
					return result, err
				}
				result.RetrievalMs += embedMs + qr.ClientMs
				result.BytesQueriedTotal += qr.BytesQueried
				for _, d := range qr.Docs {
					if !seenDoc[d.ID] {
						seenDoc[d.ID] = true
						result.RetrievedDocs = append(result.RetrievedDocs, d)
					}
				}
				toolOutput = KnowledgePrompt(qr.Docs)
			}

			messages = append(messages, map[string]any{
				"role":         "tool",
				"tool_call_id": tc.ID,
				"content":      toolOutput,
			})
		}
	}

	result.TotalMs = float64(time.Since(startAll).Microseconds()) / 1000.0
	return result, nil
}

func (c *OpenAIClient) post(ctx context.Context, path string, body, into any) error {
	encoded, err := json.Marshal(body)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://api.openai.com"+path, bytes.NewReader(encoded))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+c.apiKey)
	req.Header.Set("Content-Type", "application/json")

	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		detail, _ := io.ReadAll(io.LimitReader(resp.Body, 2048))
		return fmt.Errorf("openai %s: %s: %s", path, resp.Status, strings.TrimSpace(string(detail)))
	}
	return json.NewDecoder(resp.Body).Decode(into)
}
