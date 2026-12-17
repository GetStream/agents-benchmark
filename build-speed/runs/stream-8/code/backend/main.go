package main

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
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

	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const agentName = "kitebase-support"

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
	APIKey    string `json:"api_key"`
	UserID    string `json:"user_id"`
	Token     string `json:"token"`
	AgentName string `json:"agent_name"`
}

func mintStreamUserToken(secret, userID string, ttl time.Duration) (string, error) {
	headerJSON, err := json.Marshal(map[string]string{
		"alg": "HS256",
		"typ": "JWT",
	})
	if err != nil {
		return "", err
	}
	now := time.Now().UTC()
	payloadJSON, err := json.Marshal(map[string]any{
		"user_id": userID,
		"iat":     now.Unix(),
		"exp":     now.Add(ttl).Unix(),
	})
	if err != nil {
		return "", err
	}

	enc := base64.RawURLEncoding
	signingInput := enc.EncodeToString(headerJSON) + "." + enc.EncodeToString(payloadJSON)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(signingInput))
	sig := enc.EncodeToString(mac.Sum(nil))
	return signingInput + "." + sig, nil
}

func randomUserID() string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("kitebase-user-%d", time.Now().UnixNano())
	}
	return "kitebase-user-" + hex.EncodeToString(b[:])
}

func corsMiddleware(next http.Handler) http.Handler {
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

func makeOrderLookupTool(ordersAPIURL string) func(context.Context, GetOrderStatusInput) (any, error) {
	baseURL := strings.TrimRight(ordersAPIURL, "/")
	httpClient := &http.Client{Timeout: 10 * time.Second}

	return func(ctx context.Context, in GetOrderStatusInput) (any, error) {
		orderID := strings.ToUpper(strings.TrimSpace(in.OrderID))
		if orderID == "" {
			return map[string]any{"error": "order_not_found"}, nil
		}

		endpoint := fmt.Sprintf("%s/orders/%s", baseURL, url.PathEscape(orderID))
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("could not build order lookup request")
		}

		resp, err := httpClient.Do(req)
		if err != nil {
			log.Printf("orders API error for %s: %v", orderID, err)
			return nil, fmt.Errorf("the order lookup service is temporarily unavailable")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return nil, fmt.Errorf("could not read order lookup response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{"error": "order_not_found"}, nil
		}
		if resp.StatusCode != http.StatusOK {
			log.Printf("orders API returned %d for %s: %s", resp.StatusCode, orderID, string(body))
			return nil, fmt.Errorf("the order lookup service returned an unexpected error")
		}

		var record map[string]any
		if err := json.Unmarshal(body, &record); err != nil {
			return nil, fmt.Errorf("could not parse order lookup response")
		}

		// Privacy policy (knowledge/order-tracking.md): never expose email, name, or shipping address.
		delete(record, "customer_email")
		delete(record, "email")
		delete(record, "customer_name")
		delete(record, "shipping_address")

		return record, nil
	}
}

func askAgent(ctx context.Context, api *client.Client, message string) (string, error) {
	session, err := api.Agent(agentName).Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
	})
	if err != nil {
		return "", fmt.Errorf("creating session: %w", err)
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()

	if _, err := session.Responses.Create(ctx, message); err != nil {
		return "", fmt.Errorf("creating response: %w", err)
	}

	var roundDeltas strings.Builder
	var lastText string

	events := session.Events()
	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				if strings.TrimSpace(lastText) != "" {
					return strings.TrimSpace(lastText), nil
				}
				if strings.TrimSpace(roundDeltas.String()) != "" {
					return strings.TrimSpace(roundDeltas.String()), nil
				}
				return "", errors.New("session closed before replying")
			}

			switch event.Kind {
			case "responding":
				roundDeltas.Reset()
			case "response_delta":
				roundDeltas.WriteString(event.Text)
			case "responded":
				text := strings.TrimSpace(event.Text)
				if text == "" {
					text = strings.TrimSpace(roundDeltas.String())
				}
				if text != "" {
					lastText = text
				}
				roundDeltas.Reset()
				if !event.PendingWork {
					if lastText == "" {
						return "", errors.New("agent returned an empty reply")
					}
					return lastText, nil
				}
			case "error":
				msg := event.Error
				if msg == "" {
					msg = "agent error"
				}
				return "", errors.New(msg)
			}
		}
	}
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := os.Getenv("ORDERS_API_URL")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}
	apiKey := os.Getenv("STREAM_API_KEY")
	apiSecret := os.Getenv("STREAM_API_SECRET")
	if apiKey == "" || apiSecret == "" {
		log.Fatal("STREAM_API_KEY and STREAM_API_SECRET must be set")
	}

	api, err := client.New(stream.Backend{
		APIKey:    apiKey,
		APISecret: apiSecret,
	})
	if err != nil {
		log.Fatalf("creating Stream client: %v", err)
	}

	err = tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the status, items, carrier, tracking number, estimated delivery date, and status detail for a specific Kitebase store order by its order ID (e.g., ORD-1001). Call only when the user asks about a specific order.",
		makeOrderLookupTool(ordersAPIURL),
	)
	if err != nil {
		log.Fatalf("registering get_order_status tool: %v", err)
	}

	dispatch, err := stream.NewDispatch(stream.DispatchOptions{
		Backend: api.Backend(),
	})
	if err != nil {
		log.Fatalf("creating dispatch worker: %v", err)
	}
	dispatch.Host(api, 20*time.Second)

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("starting Stream Agents dispatch worker (orders API: %s)", ordersAPIURL)
		if err := dispatch.Run(ctx); err != nil && !errors.Is(err, context.Canceled) {
			log.Printf("dispatch worker exited with error: %v", err)
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		workerID := dispatch.WorkerID()
		if workerID == "" {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusServiceUnavailable)
			_ = json.NewEncoder(w).Encode(map[string]any{
				"status": "connecting",
			})
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status":    "ok",
			"worker_id": workerID,
		})
	})

	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
			http.Error(w, `{"error":"invalid_json"}`, http.StatusBadRequest)
			return
		}
		msg := strings.TrimSpace(req.Message)
		if msg == "" {
			http.Error(w, `{"error":"empty_message"}`, http.StatusBadRequest)
			return
		}

		chatCtx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer cancel()

		reply, err := askAgent(chatCtx, api, msg)
		if err != nil {
			log.Printf("POST /chat error: %v", err)
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusInternalServerError)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
			return
		}

		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(chatResponse{Reply: reply})
	})

	tokenHandler := func(w http.ResponseWriter, r *http.Request) {
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomUserID()
		}
		token, err := mintStreamUserToken(apiSecret, userID, 2*time.Hour)
		if err != nil {
			http.Error(w, `{"error":"token_mint_failed"}`, http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(tokenResponse{
			APIKey:    apiKey,
			UserID:    userID,
			Token:     token,
			AgentName: agentName,
		})
	}
	mux.HandleFunc("GET /api/agent-token", tokenHandler)
	mux.HandleFunc("POST /api/agent-token", tokenHandler)

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           corsMiddleware(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdownCtx)
	}()

	log.Printf("Kitebase Support backend listening on :%s", port)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}
