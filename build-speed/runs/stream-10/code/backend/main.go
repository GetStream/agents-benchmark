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
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/GetStream/agents-go/client"
	"github.com/GetStream/agents-go/stream"
	"github.com/GetStream/agents-go/tools"
)

const defaultAgentName = "kitebase-support-s10"

type GetOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The order ID to look up, for example ORD-1001"`
}

type chatRequest struct {
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type tokenResponse struct {
	APIKey    string `json:"apiKey"`
	UserID    string `json:"userId"`
	Token     string `json:"token"`
	AgentName string `json:"agentName"`
}

func randomUserID(prefix string) string {
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		return fmt.Sprintf("%s-%d", prefix, time.Now().UnixNano())
	}
	return fmt.Sprintf("%s-%s", prefix, hex.EncodeToString(b))
}

func withCORS(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next(w, r)
	}
}

func lookupOrder(ctx context.Context, httpClient *http.Client, ordersAPIURL, rawOrderID string) (map[string]any, int, error) {
	orderID := strings.TrimSpace(rawOrderID)
	if orderID == "" {
		return map[string]any{
			"error":   "missing_order_id",
			"message": "Please provide an order ID such as ORD-1001.",
		}, http.StatusBadRequest, nil
	}

	endpoint := ordersAPIURL + "/orders/" + url.PathEscape(orderID)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, http.StatusInternalServerError, fmt.Errorf("failed to build order lookup request")
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		log.Printf("orders API error for %s: %v", orderID, err)
		return nil, http.StatusBadGateway, fmt.Errorf("unable to reach orders service right now")
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, http.StatusBadGateway, fmt.Errorf("failed to read order lookup response")
	}

	if resp.StatusCode == http.StatusNotFound {
		return map[string]any{
			"error":    "order_not_found",
			"order_id": orderID,
			"message":  fmt.Sprintf("No order found with ID %s.", orderID),
		}, http.StatusNotFound, nil
	}
	if resp.StatusCode != http.StatusOK {
		log.Printf("orders API returned %d for %s: %s", resp.StatusCode, orderID, string(body))
		return nil, http.StatusBadGateway, fmt.Errorf("orders service returned status %d", resp.StatusCode)
	}

	var raw map[string]any
	if err := json.Unmarshal(body, &raw); err != nil {
		return map[string]any{"raw": string(body)}, http.StatusOK, nil
	}
	// Never expose private personal fields (email, name, shipping address).
	delete(raw, "customer_email")
	delete(raw, "customer_name")
	delete(raw, "shipping_address")
	delete(raw, "email")
	delete(raw, "name")
	delete(raw, "address")
	return raw, http.StatusOK, nil
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}
	agentName := strings.TrimSpace(os.Getenv("AGENT_NAME"))
	if agentName == "" {
		agentName = defaultAgentName
	}
	streamAPIKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("create stream agents client: %v", err)
	}

	httpClient := &http.Client{Timeout: 15 * time.Second}

	// Session-scoped tool registry so every /chat session handles get_order_status directly
	// in this process (never colliding with other concurrent workers on the shared Stream app).
	sessionTools := tools.NewRegistry()
	err = tools.Register(
		sessionTools,
		"get_order_status",
		"Look up the current status, items, carrier, tracking number, and estimated delivery date of a specific Kitebase Scribe store order by order_id (e.g. ORD-1001). Use only for questions about a specific order.",
		func(ctx context.Context, in GetOrderStatusInput) (any, error) {
			result, _, err := lookupOrder(ctx, httpClient, ordersAPIURL, in.OrderID)
			if err != nil {
				return nil, err
			}
			return result, nil
		},
	)
	if err != nil {
		log.Fatalf("register get_order_status tool: %v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	mux := http.NewServeMux()

	mux.HandleFunc("/health", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"status":"ok"}`))
	}))

	mux.HandleFunc("/api/agent-token", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomUserID("kitebase-user")
		}
		token, err := api.CreateUserToken(userID, client.UserTokenOptions{
			Validity: 2 * time.Hour,
		})
		if err != nil {
			log.Printf("create user token failed: %v", err)
			http.Error(w, "failed to mint token", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tokenResponse{
			APIKey:    streamAPIKey,
			UserID:    userID,
			Token:     token,
			AgentName: agentName,
		})
	}))

	mux.HandleFunc("/api/orders/", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		rawID := strings.TrimPrefix(r.URL.Path, "/api/orders/")
		if unescaped, err := url.PathUnescape(rawID); err == nil {
			rawID = unescaped
		}
		result, statusCode, err := lookupOrder(r.Context(), httpClient, ordersAPIURL, rawID)
		if err != nil {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(statusCode)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(statusCode)
		_ = json.NewEncoder(w).Encode(result)
	}))

	mux.HandleFunc("/chat", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		var req chatRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid JSON body", http.StatusBadRequest)
			return
		}
		msg := strings.TrimSpace(req.Message)
		if msg == "" {
			http.Error(w, "message is required", http.StatusBadRequest)
			return
		}

		turnCtx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
		defer cancel()

		reply, err := askAgent(turnCtx, api, agentName, sessionTools, msg)
		if err != nil {
			log.Printf("POST /chat failed: %v", err)
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusInternalServerError)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
			return
		}

		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(chatResponse{Reply: reply})
	}))

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdownCtx)
	}()

	log.Printf("Kitebase Support backend listening on :%s (agent=%s, orders=%s)", port, agentName, ordersAPIURL)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("http server failed: %v", err)
	}
}

func askAgent(ctx context.Context, api *client.Client, agentName string, sessionTools *tools.Registry, message string) (string, error) {
	session, err := api.Agent(agentName).Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
		Tools:     sessionTools,
	})
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()

	if _, err := session.Responses.Create(ctx, message); err != nil {
		return "", fmt.Errorf("create response: %w", err)
	}

	var deltaBuf strings.Builder
	var lastReply string

	for {
		select {
		case <-ctx.Done():
			if lastReply != "" {
				return lastReply, nil
			}
			return "", ctx.Err()
		case event, ok := <-session.Events():
			if !ok {
				if lastReply != "" {
					return lastReply, nil
				}
				if s := strings.TrimSpace(deltaBuf.String()); s != "" {
					return s, nil
				}
				return "", fmt.Errorf("session event stream closed before response completed")
			}

			switch event.Kind {
			case "responding":
				deltaBuf.Reset()
			case "response_delta":
				deltaBuf.WriteString(event.Text)
			case "responded":
				reply := strings.TrimSpace(event.Text)
				if reply == "" {
					reply = strings.TrimSpace(deltaBuf.String())
				}
				if reply != "" {
					lastReply = reply
				}
				if !event.PendingWork {
					return lastReply, nil
				}
				deltaBuf.Reset()
			case "error":
				errMsg := event.Error
				if errMsg == "" {
					errMsg = "agent error"
				}
				return "", fmt.Errorf("%s", errMsg)
			}
		}
	}
}
