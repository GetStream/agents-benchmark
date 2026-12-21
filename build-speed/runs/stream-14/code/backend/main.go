package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/GetStream/stream-agents-go/client"
	"github.com/GetStream/stream-agents-go/stream"
	"github.com/GetStream/stream-agents-go/tools"
)

const defaultAgentName = "kitebase-support-s14"

type GetOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order ID to look up, for example ORD-1001"`
}

type chatRequest struct {
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type agentTokenResponse struct {
	APIKey    string `json:"api_key"`
	AgentName string `json:"agent_name"`
	UserID    string `json:"user_id"`
	Token     string `json:"token"`
}

// dispatchReadyHandler wraps an slog.Handler and marks toolsHosted true when
// Stream's dispatch router confirms this worker's hosted tools.
type dispatchReadyHandler struct {
	inner       slog.Handler
	toolsHosted *atomic.Bool
}

func (h *dispatchReadyHandler) Enabled(ctx context.Context, level slog.Level) bool {
	return h.inner.Enabled(ctx, level)
}

func (h *dispatchReadyHandler) Handle(ctx context.Context, record slog.Record) error {
	if strings.Contains(record.Message, "sends this worker's tools here") {
		h.toolsHosted.Store(true)
	}
	return h.inner.Handle(ctx, record)
}

func (h *dispatchReadyHandler) WithAttrs(attrs []slog.Attr) slog.Handler {
	return &dispatchReadyHandler{inner: h.inner.WithAttrs(attrs), toolsHosted: h.toolsHosted}
}

func (h *dispatchReadyHandler) WithGroup(name string) slog.Handler {
	return &dispatchReadyHandler{inner: h.inner.WithGroup(name), toolsHosted: h.toolsHosted}
}

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	agentName := strings.TrimSpace(os.Getenv("AGENT_NAME"))
	if agentName == "" {
		agentName = defaultAgentName
	}
	ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
	if ordersAPIURL == "" {
		logger.Warn("ORDERS_API_URL is not set; get_order_status will fail until configured")
	}
	streamAPIKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	if streamAPIKey == "" {
		logger.Error("STREAM_API_KEY is required")
		os.Exit(1)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	api, err := client.New(stream.Backend{}, client.WithLogger(logger))
	if err != nil {
		logger.Error("failed to initialize Stream Agents client", "error", err)
		os.Exit(1)
	}

	httpClient := &http.Client{Timeout: 15 * time.Second}

	getOrderStatus := func(callCtx context.Context, in GetOrderStatusInput) (any, error) {
		orderID := strings.TrimSpace(in.OrderID)
		if orderID == "" {
			return map[string]any{
				"found": false,
				"error": "missing_order_id",
			}, nil
		}
		if ordersAPIURL == "" {
			return nil, errors.New("order lookup service is not configured")
		}

		endpoint := ordersAPIURL + "/orders/" + url.PathEscape(orderID)
		req, err := http.NewRequestWithContext(callCtx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("could not prepare lookup for order %s", orderID)
		}

		resp, err := httpClient.Do(req)
		if err != nil {
			logger.Warn("orders API request failed", "order_id", orderID, "error", err)
			return nil, fmt.Errorf("could not reach the order lookup service for order %s", orderID)
		}
		defer resp.Body.Close()

		bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if err != nil {
			return nil, fmt.Errorf("could not read order lookup response for %s", orderID)
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"found":    false,
				"error":    "order_not_found",
				"order_id": orderID,
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			logger.Warn("orders API returned non-200", "order_id", orderID, "status", resp.StatusCode)
			return nil, fmt.Errorf("order lookup service returned status %d for order %s", resp.StatusCode, orderID)
		}

		var order map[string]any
		if err := json.Unmarshal(bodyBytes, &order); err != nil {
			return nil, fmt.Errorf("could not parse order details for %s", orderID)
		}

		// Strip private customer details so the model can never reveal them.
		delete(order, "customer_email")
		delete(order, "customer_name")
		delete(order, "shipping_address")
		delete(order, "address")
		order["found"] = true

		return order, nil
	}

	err = tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the live status, items, carrier, tracking number, and estimated delivery date for a specific Kitebase store order by order_id (for example ORD-1001). Only call this when the customer asks about a specific order.",
		getOrderStatus,
		tools.DisplayTitle("Looking up order status"),
		tools.Timeout(15*time.Second),
	)
	if err != nil {
		logger.Error("failed to register get_order_status tool", "error", err)
		os.Exit(1)
	}

	var toolsHosted atomic.Bool
	dispatchLogger := slog.New(&dispatchReadyHandler{
		inner:       logger.Handler(),
		toolsHosted: &toolsHosted,
	})

	dispatch, err := stream.NewDispatch(stream.DispatchOptions{
		Backend:     api.Backend(),
		Capacity:    16,
		ReportEvery: 15 * time.Second,
		LogEvery:    time.Minute,
		Logger:      dispatchLogger,
	})
	if err != nil {
		logger.Error("failed to create Stream dispatch worker", "error", err)
		os.Exit(1)
	}
	dispatch.Host(api, 30*time.Second)

	go func() {
		if err := dispatch.Run(ctx); err != nil && ctx.Err() == nil {
			logger.Error("Stream dispatch worker exited with error", "error", err)
			stop()
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		if !toolsHosted.Load() || dispatch.WorkerID() == "" {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{
			"status": "ok",
			"agent":  agentName,
		})
	})

	mux.HandleFunc("/api/agent-token", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = "kb-" + randomHex(8)
		}
		token, err := api.CreateUserToken(userID, client.UserTokenOptions{
			Validity: 2 * time.Hour,
		})
		if err != nil {
			logger.Error("failed to mint user token", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed_to_mint_token"})
			return
		}
		writeJSON(w, http.StatusOK, agentTokenResponse{
			APIKey:    streamAPIKey,
			AgentName: agentName,
			UserID:    userID,
			Token:     token,
		})
	})

	mux.HandleFunc("/chat", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
			return
		}

		var req chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_json"})
			return
		}
		message := strings.TrimSpace(req.Message)
		if message == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "empty_message"})
			return
		}

		reqCtx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer cancel()

		reply, err := runChatTurnWithRetry(reqCtx, api, agentName, message, logger)
		if err != nil {
			logger.Error("chat turn failed after retries", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "chat_failed"})
			return
		}

		writeJSON(w, http.StatusOK, chatResponse{Reply: strings.TrimSpace(reply)})
	})

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdownCtx)
	}()

	logger.Info("starting Kitebase Support backend", "port", port, "agent", agentName, "orders_api_url", ordersAPIURL)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("HTTP server error", "error", err)
		os.Exit(1)
	}
}

func runChatTurnWithRetry(ctx context.Context, api *client.Client, agentName, message string, logger *slog.Logger) (string, error) {
	const maxAttempts = 3
	var lastErr error
	for attempt := 1; attempt <= maxAttempts; attempt++ {
		reply, err := runSingleChatTurn(ctx, api, agentName, message)
		if err == nil {
			return reply, nil
		}
		lastErr = err
		if ctx.Err() != nil || attempt == maxAttempts {
			break
		}
		logger.Warn("transient chat turn error, retrying", "attempt", attempt, "error", err)
		backoff := time.Duration(attempt) * 750 * time.Millisecond
		select {
		case <-time.After(backoff):
		case <-ctx.Done():
			return "", ctx.Err()
		}
	}
	return "", lastErr
}

func runSingleChatTurn(ctx context.Context, api *client.Client, agentName, message string) (string, error) {
	session, err := api.Agent(agentName).Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
	})
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	defer func() {
		closeCtx, closeCancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer closeCancel()
		_ = session.Close(closeCtx)
	}()

	resp, err := session.Responses.Create(ctx, message)
	if err != nil {
		return "", fmt.Errorf("create response: %w", err)
	}

	reply, err := resp.Text(ctx)
	if err != nil {
		return "", fmt.Errorf("read response: %w", err)
	}
	return reply, nil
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

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func randomHex(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		return fmt.Sprintf("%d", time.Now().UnixNano())
	}
	return hex.EncodeToString(b)
}
