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

const defaultAgentName = "kitebase-support-s15"

type GetOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order number, for example ORD-1001"`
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

func randomID(prefix string) string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("%s-%d", prefix, time.Now().UnixNano())
	}
	return fmt.Sprintf("%s-%s", prefix, hex.EncodeToString(b[:]))
}

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "21153"
	}
	agentName := strings.TrimSpace(os.Getenv("STREAM_AGENT_NAME"))
	if agentName == "" {
		agentName = defaultAgentName
	}
	apiKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	if apiKey == "" {
		logger.Error("STREAM_API_KEY is not set")
		os.Exit(1)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	api, err := client.New(stream.Backend{})
	if err != nil {
		logger.Error("failed to create Stream Agents client", "error", err)
		os.Exit(1)
	}

	httpClient := &http.Client{Timeout: 15 * time.Second}

	getOrderStatus := func(callCtx context.Context, in GetOrderStatusInput) (any, error) {
		orderID := strings.ToUpper(strings.TrimSpace(in.OrderID))
		if orderID == "" {
			return nil, errors.New("order_id is required")
		}
		ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
		if ordersAPIURL == "" {
			return nil, errors.New("order lookup service is not configured")
		}

		endpoint := ordersAPIURL + "/orders/" + url.PathEscape(orderID)
		req, err := http.NewRequestWithContext(callCtx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, errors.New("failed to look up order")
		}
		resp, err := httpClient.Do(req)
		if err != nil {
			return nil, errors.New("order lookup service is temporarily unavailable")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if err != nil {
			return nil, errors.New("failed to read order lookup response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"error":    "order_not_found",
				"order_id": orderID,
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("order lookup failed with status %d", resp.StatusCode)
		}

		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, errors.New("failed to parse order data")
		}
		// Never expose private customer details to the model.
		delete(order, "customer_email")
		delete(order, "email")
		delete(order, "customer_name")
		delete(order, "name")
		delete(order, "shipping_address")
		delete(order, "address")
		return order, nil
	}

	err = tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the status, items, carrier, tracking number, ETA, and status detail of a specific Kitebase store order by order_id (for example ORD-1001). Only call this for questions about a specific order.",
		getOrderStatus,
		tools.DisplayTitle("Looking up order status"),
		tools.Timeout(20*time.Second),
	)
	if err != nil {
		logger.Error("failed to register get_order_status tool", "error", err)
		os.Exit(1)
	}

	dispatch, err := stream.NewDispatch(stream.DispatchOptions{
		Backend:     api.Backend(),
		Capacity:    32,
		ReportEvery: 15 * time.Second,
		LogEvery:    time.Minute,
		Logger:      logger,
	})
	if err != nil {
		logger.Error("failed to create dispatch worker", "error", err)
		os.Exit(1)
	}
	dispatch.Host(api, 30*time.Second)

	go func() {
		if err := dispatch.Run(ctx); err != nil && ctx.Err() == nil {
			logger.Error("dispatch worker exited with error", "error", err)
		}
	}()

	var readyAt atomic.Int64
	go func() {
		ticker := time.NewTicker(50 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				if dispatch.WorkerID() != "" {
					readyAt.Store(time.Now().Add(300 * time.Millisecond).UnixNano())
					return
				}
			}
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		workerID := dispatch.WorkerID()
		t := readyAt.Load()
		if workerID == "" || t == 0 || time.Now().UnixNano() < t {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{
			"status":    "ok",
			"agent":     agentName,
			"worker_id": workerID,
		})
	})

	mux.HandleFunc("/api/token", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomID("kitebase-user")
		}
		token, err := api.CreateUserToken(userID, client.UserTokenOptions{
			Validity: 2 * time.Hour,
		})
		if err != nil {
			logger.Error("failed to mint user token", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to mint token"})
			return
		}
		writeJSON(w, http.StatusOK, tokenResponse{
			APIKey:    apiKey,
			AgentName: agentName,
			UserID:    userID,
			Token:     token,
		})
	})

	mux.HandleFunc("/chat", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		var req chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json body"})
			return
		}
		message := strings.TrimSpace(req.Message)
		if message == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
			return
		}

		reqCtx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
		defer cancel()

		session, err := api.Agent(agentName).Sessions.Create(reqCtx, client.SessionOptions{
			Incognito: true,
			Tools:     api.Tools(),
		})
		if err != nil {
			logger.Error("failed to create agent session", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to start conversation"})
			return
		}
		defer func() {
			closeCtx, closeCancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer closeCancel()
			_ = session.Close(closeCtx)
		}()

		resp, err := session.Responses.Create(reqCtx, message)
		if err != nil {
			logger.Error("failed to create response", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to send message"})
			return
		}

		reply, err := resp.Text(reqCtx)
		if err != nil {
			logger.Error("failed to read response text", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "failed to read reply"})
			return
		}

		writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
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

	logger.Info("starting Kitebase Support backend", "port", port, "agent", agentName, "orders_api_url", os.Getenv("ORDERS_API_URL"))
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("http server error", "error", err)
		os.Exit(1)
	}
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

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
