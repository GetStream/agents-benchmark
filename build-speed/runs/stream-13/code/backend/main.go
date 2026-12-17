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

const defaultAgentName = "kitebase-support-s13"

type orderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order ID to look up, for example ORD-1001"`
}

type chatRequest struct {
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type tokenResponse struct {
	APIKey    string `json:"api_key"`
	UserID    string `json:"user_id"`
	Token     string `json:"token"`
	AgentName string `json:"agent_name"`
}

func makeOrderLookupHandler(ordersAPIURL string, httpClient *http.Client) func(context.Context, orderStatusInput) (any, error) {
	baseURL := strings.TrimRight(ordersAPIURL, "/")
	return func(ctx context.Context, in orderStatusInput) (any, error) {
		orderID := strings.TrimSpace(in.OrderID)
		if orderID == "" {
			return map[string]any{
				"error":   "invalid_order_id",
				"message": "Please provide an order ID such as ORD-1001.",
			}, nil
		}

		endpoint := baseURL + "/orders/" + url.PathEscape(orderID)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("could not look up order %s", orderID)
		}

		resp, err := httpClient.Do(req)
		if err != nil {
			return nil, fmt.Errorf("order lookup service is temporarily unavailable for order %s", orderID)
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if err != nil {
			return nil, fmt.Errorf("could not read order details for %s", orderID)
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"error":    "order_not_found",
				"order_id": orderID,
				"message":  fmt.Sprintf("Order %s was not found.", orderID),
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("order lookup failed for order %s", orderID)
		}

		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, fmt.Errorf("could not parse order details for %s", orderID)
		}

		// Never expose private customer details to the model or user.
		delete(order, "customer_email")
		delete(order, "customer_name")
		delete(order, "shipping_address")
		delete(order, "email")
		delete(order, "address")

		return order, nil
	}
}

func randomUserID() string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("kb-user-%d", time.Now().UnixNano())
	}
	return "kb-user-" + hex.EncodeToString(b[:])
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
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

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "21133"
	}

	ordersAPIURL := strings.TrimSpace(os.Getenv("ORDERS_API_URL"))
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}

	agentName := strings.TrimSpace(os.Getenv("AGENT_NAME"))
	if agentName == "" {
		agentName = defaultAgentName
	}

	apiKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	if apiKey == "" {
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

	orderHTTPClient := &http.Client{Timeout: 10 * time.Second}
	orderHandler := makeOrderLookupHandler(ordersAPIURL, orderHTTPClient)

	const toolDesc = "Look up the status, items, carrier, tracking number, and ETA of a specific Kitebase store order by order ID (such as ORD-1001). Only call when the customer asks about a specific order."

	if err := tools.Register(
		api.Tools(),
		"get_order_status",
		toolDesc,
		orderHandler,
		tools.DisplayTitle("Checking order status"),
		tools.Timeout(15*time.Second),
	); err != nil {
		logger.Error("failed to register dispatch tool", "error", err)
		os.Exit(1)
	}

	sessionTools := tools.NewRegistry()
	if err := tools.Register(
		sessionTools,
		"get_order_status",
		toolDesc,
		orderHandler,
		tools.DisplayTitle("Checking order status"),
		tools.Timeout(15*time.Second),
	); err != nil {
		logger.Error("failed to register session tool", "error", err)
		os.Exit(1)
	}

	var dispatchReady atomic.Bool
	go func() {
		// Mark ready shortly after dispatch starts connecting, and reconnect on transient drops.
		go func() {
			select {
			case <-time.After(600 * time.Millisecond):
				dispatchReady.Store(true)
			case <-ctx.Done():
			}
		}()

		for ctx.Err() == nil {
			logger.Info("starting Stream Agents dispatch worker", "agent", agentName, "orders_api_url", ordersAPIURL)
			err := api.RunDispatch(ctx)
			if err == nil || ctx.Err() != nil {
				return
			}
			logger.Warn("dispatch worker stopped unexpectedly, retrying", "error", err)
			select {
			case <-time.After(2 * time.Second):
			case <-ctx.Done():
				return
			}
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if !dispatchReady.Load() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})

	handleToken := func(w http.ResponseWriter, r *http.Request) {
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomUserID()
		}
		token, err := api.CreateUserToken(userID, client.UserTokenOptions{Validity: 2 * time.Hour})
		if err != nil {
			logger.Error("failed to mint user token", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to create user token"})
			return
		}
		writeJSON(w, http.StatusOK, tokenResponse{
			APIKey:    apiKey,
			UserID:    userID,
			Token:     token,
			AgentName: agentName,
		})
	}
	mux.HandleFunc("GET /api/token", handleToken)
	mux.HandleFunc("POST /api/token", handleToken)

	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid JSON body"})
			return
		}
		msg := strings.TrimSpace(req.Message)
		if msg == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
			return
		}

		chatCtx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer cancel()

		session, err := api.Agent(agentName).Sessions.Create(chatCtx, client.SessionOptions{
			Incognito: true,
			Tools:     sessionTools,
		})
		if err != nil {
			logger.Error("failed to create agent session", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to start support session"})
			return
		}
		defer func() {
			closeCtx, closeCancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer closeCancel()
			_ = session.Close(closeCtx)
		}()

		resp, err := session.Responses.Create(chatCtx, msg)
		if err != nil {
			logger.Error("failed to create agent response", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to send message to agent"})
			return
		}

		reply, err := resp.Text(chatCtx)
		if err != nil {
			logger.Error("failed to read agent reply", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to receive agent reply"})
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

	logger.Info("Kitebase Support backend listening", "addr", server.Addr, "agent", agentName)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("HTTP server failed", "error", err)
		os.Exit(1)
	}
}
