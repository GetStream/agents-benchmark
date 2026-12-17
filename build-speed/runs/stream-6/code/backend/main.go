package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	getstream "github.com/GetStream/getstream-go/v5"

	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

type getOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order ID such as ORD-1001,required"`
}

type chatRequest struct {
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type tokenResponse struct {
	APIKey    string `json:"apiKey"`
	AgentName string `json:"agentName"`
	UserID    string `json:"userId"`
	Token     string `json:"token"`
}

// readyLogHandler wraps an slog.Handler and marks dispatch ready once Stream's router
// acknowledges host_tools ("the router sends this worker's tools here").
type readyLogHandler struct {
	inner slog.Handler
	ready *atomic.Bool
}

func (h *readyLogHandler) Enabled(ctx context.Context, level slog.Level) bool {
	return h.inner.Enabled(ctx, level)
}

func (h *readyLogHandler) Handle(ctx context.Context, r slog.Record) error {
	if strings.Contains(r.Message, "the router sends this worker's tools here") {
		h.ready.Store(true)
	}
	return h.inner.Handle(ctx, r)
}

func (h *readyLogHandler) WithAttrs(attrs []slog.Attr) slog.Handler {
	return &readyLogHandler{inner: h.inner.WithAttrs(attrs), ready: h.ready}
}

func (h *readyLogHandler) WithGroup(name string) slog.Handler {
	return &readyLogHandler{inner: h.inner.WithGroup(name), ready: h.ready}
}

func randomID(prefix string) string {
	b := make([]byte, 12)
	if _, err := rand.Read(b); err != nil {
		return fmt.Sprintf("%s-%d", prefix, time.Now().UnixNano())
	}
	return prefix + "-" + hex.EncodeToString(b)
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func makeOrderLookupTool(ordersAPIURL string) func(context.Context, getOrderStatusInput) (any, error) {
	baseURL := strings.TrimRight(ordersAPIURL, "/")
	httpClient := &http.Client{Timeout: 10 * time.Second}

	return func(ctx context.Context, in getOrderStatusInput) (any, error) {
		orderID := strings.ToUpper(strings.TrimSpace(in.OrderID))
		if orderID == "" {
			return map[string]any{
				"error":   "invalid_order_id",
				"message": "Please provide an order ID such as ORD-1001.",
			}, nil
		}

		endpoint := fmt.Sprintf("%s/orders/%s", baseURL, url.PathEscape(orderID))
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("creating order lookup request: %w", err)
		}

		resp, err := httpClient.Do(req)
		if err != nil {
			return nil, fmt.Errorf("orders service unavailable")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return nil, fmt.Errorf("reading orders service response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"error":    "order_not_found",
				"order_id": orderID,
				"message":  "No order was found with that order ID.",
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("orders service returned HTTP %d", resp.StatusCode)
		}

		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, fmt.Errorf("invalid order record")
		}

		// Defense-in-depth privacy: strip customer_email so it can never be revealed.
		delete(order, "customer_email")
		return order, nil
	}
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := strings.TrimSpace(os.Getenv("ORDERS_API_URL"))
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}
	agentName := strings.TrimSpace(os.Getenv("AGENT_NAME"))
	if agentName == "" {
		agentName = "kitebase-support"
	}
	apiKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	apiSecret := strings.TrimSpace(os.Getenv("STREAM_API_SECRET"))
	if apiKey == "" || apiSecret == "" {
		log.Fatal("STREAM_API_KEY and STREAM_API_SECRET must be set")
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	api, err := client.New(stream.Backend{
		APIKey:    apiKey,
		APISecret: apiSecret,
	})
	if err != nil {
		log.Fatalf("initializing Stream Agents client: %v", err)
	}

	streamClient, err := getstream.NewClient(apiKey, apiSecret)
	if err != nil {
		log.Fatalf("initializing Stream token client: %v", err)
	}

	err = tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the status, items, carrier, tracking number, ETA, and status detail for a specific Kitebase store order by order_id (for example ORD-1001). Only call this tool when the customer asks about a specific order.",
		makeOrderLookupTool(ordersAPIURL),
		tools.DisplayTitle("Checking order status"),
	)
	if err != nil {
		log.Fatalf("registering get_order_status tool: %v", err)
	}

	var dispatchReady atomic.Bool
	baseHandler := slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo})
	dispatchLogger := slog.New(&readyLogHandler{inner: baseHandler, ready: &dispatchReady})

	dispatch, err := stream.NewDispatch(stream.DispatchOptions{
		Backend: api.Backend(),
		Logger:  dispatchLogger,
	})
	if err != nil {
		log.Fatalf("creating dispatch worker: %v", err)
	}
	dispatch.Host(api, 0)

	go func() {
		for {
			if err := dispatch.Run(ctx); err != nil && !errors.Is(err, context.Canceled) {
				dispatchReady.Store(false)
				slog.Error("dispatch worker exited, restarting", "error", err)
				select {
				case <-ctx.Done():
					return
				case <-time.After(time.Second):
				}
				continue
			}
			return
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if !dispatchReady.Load() {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = w.Write([]byte(`{"status":"starting"}`))
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"status":"ok"}`))
	})

	handleToken := func(w http.ResponseWriter, r *http.Request) {
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomID("kitebase-user")
		}
		token, err := streamClient.CreateToken(userID, getstream.WithExpiration(2*time.Hour))
		if err != nil {
			http.Error(w, "failed to mint token", http.StatusInternalServerError)
			return
		}
		if r.URL.Query().Get("format") == "text" {
			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write([]byte(token))
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(tokenResponse{
			APIKey:    apiKey,
			AgentName: agentName,
			UserID:    userID,
			Token:     token,
		})
	}
	mux.HandleFunc("GET /api/agent-token", handleToken)
	mux.HandleFunc("POST /api/agent-token", handleToken)

	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req chatRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid JSON request body", http.StatusBadRequest)
			return
		}
		msg := strings.TrimSpace(req.Message)
		if msg == "" {
			http.Error(w, "message is required", http.StatusBadRequest)
			return
		}

		turnCtx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer cancel()

		session, err := api.Agent(agentName).Sessions.Create(turnCtx, client.SessionOptions{
			Incognito: true,
		})
		if err != nil {
			slog.Error("failed to create agent session", "error", err)
			http.Error(w, "failed to create agent session", http.StatusBadGateway)
			return
		}
		defer func() {
			closeCtx, closeCancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer closeCancel()
			_ = session.Close(closeCtx)
		}()

		if _, err := session.Responses.Create(turnCtx, msg); err != nil {
			slog.Error("failed to create response", "error", err)
			http.Error(w, "failed to send message to agent", http.StatusBadGateway)
			return
		}

		var deltas strings.Builder
		var finalReply string
		events := session.Events()

	eventLoop:
		for {
			select {
			case <-turnCtx.Done():
				http.Error(w, "timed out waiting for agent reply", http.StatusGatewayTimeout)
				return
			case event, ok := <-events:
				if !ok {
					break eventLoop
				}
				switch event.Kind {
				case "responding":
					deltas.Reset()
				case "response_delta":
					deltas.WriteString(event.Text)
				case "responded":
					if !event.PendingWork {
						if strings.TrimSpace(event.Text) != "" {
							finalReply = event.Text
						} else {
							finalReply = deltas.String()
						}
						break eventLoop
					}
				case "error":
					slog.Error("agent session error", "error", event.Error)
					http.Error(w, "agent error: "+event.Error, http.StatusBadGateway)
					return
				}
			}
		}

		if strings.TrimSpace(finalReply) == "" {
			finalReply = deltas.String()
		}

		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(chatResponse{Reply: finalReply})
	})

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdownCtx)
	}()

	slog.Info("starting Kitebase Support Go backend", "port", port, "orders_api_url", ordersAPIURL, "agent", agentName)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("HTTP server error: %v", err)
	}
}
