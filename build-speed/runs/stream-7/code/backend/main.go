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
	"sync/atomic"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

type GetOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order ID (for example ORD-1001)"`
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

func mintStreamToken(userID, apiSecret string, ttl time.Duration) (string, error) {
	headerJSON, err := json.Marshal(map[string]string{
		"alg": "HS256",
		"typ": "JWT",
	})
	if err != nil {
		return "", err
	}
	now := time.Now().Unix()
	payloadJSON, err := json.Marshal(map[string]any{
		"user_id": userID,
		"iat":     now,
		"exp":     now + int64(ttl.Seconds()),
	})
	if err != nil {
		return "", err
	}

	enc := base64.RawURLEncoding
	signingInput := enc.EncodeToString(headerJSON) + "." + enc.EncodeToString(payloadJSON)

	mac := hmac.New(sha256.New, []byte(apiSecret))
	mac.Write([]byte(signingInput))
	sig := enc.EncodeToString(mac.Sum(nil))
	return signingInput + "." + sig, nil
}

func randomUserID() string {
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		return fmt.Sprintf("kb-user-%d", time.Now().UnixNano())
	}
	return "kb-user-" + hex.EncodeToString(b)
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

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	apiKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	apiSecret := strings.TrimSpace(os.Getenv("STREAM_API_SECRET"))
	ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
	agentName := strings.TrimSpace(os.Getenv("AGENT_NAME"))
	if agentName == "" {
		agentName = "kitebase-support"
	}

	if apiKey == "" || apiSecret == "" {
		log.Fatal("STREAM_API_KEY and STREAM_API_SECRET must be set")
	}
	if ordersAPIURL == "" {
		log.Fatal("ORDERS_API_URL must be set")
	}

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("creating stream agents client: %v", err)
	}

	httpClient := &http.Client{Timeout: 10 * time.Second}

	getOrderStatus := func(ctx context.Context, in GetOrderStatusInput) (any, error) {
		orderID := strings.TrimSpace(in.OrderID)
		if orderID == "" {
			return map[string]any{
				"error":   "invalid_order_id",
				"message": "An order_id is required.",
			}, nil
		}

		endpoint := ordersAPIURL + "/orders/" + url.PathEscape(orderID)
		log.Printf("[tool] get_order_status order_id=%s -> %s", orderID, endpoint)

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("failed to build orders request")
		}
		resp, err := httpClient.Do(req)
		if err != nil {
			log.Printf("[tool] get_order_status error: %v", err)
			return nil, fmt.Errorf("unable to reach the orders service right now")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if err != nil {
			return nil, fmt.Errorf("failed to read orders service response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"error":    "order_not_found",
				"order_id": orderID,
				"message":  fmt.Sprintf("Order %s was not found.", orderID),
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			log.Printf("[tool] get_order_status unexpected status %d: %s", resp.StatusCode, string(body))
			return nil, fmt.Errorf("orders service returned status %d", resp.StatusCode)
		}

		var result map[string]any
		if err := json.Unmarshal(body, &result); err != nil {
			return string(body), nil
		}
		// Never pass private customer PII fields to the model (per order-tracking privacy policy).
		delete(result, "customer_email")
		delete(result, "email")
		delete(result, "customer_name")
		delete(result, "name")
		delete(result, "shipping_address")
		delete(result, "address")
		return result, nil
	}

	err = tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the status, items, carrier, tracking number, ETA, and status details for a specific Kitebase store order by its order_id (e.g. ORD-1001). Call this tool ONLY when the customer asks about a specific order.",
		getOrderStatus,
		tools.DisplayTitle("Checking order status"),
		tools.Timeout(20*time.Second),
	)
	if err != nil {
		log.Fatalf("registering get_order_status tool: %v", err)
	}

	rootCtx, cancel := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()

	var dispatchStarted atomic.Bool
	go func() {
		for {
			if rootCtx.Err() != nil {
				return
			}
			log.Printf("[dispatch] starting Stream Agents tool dispatch worker for agent=%s", agentName)
			dispatchStarted.Store(true)
			err := api.RunDispatch(rootCtx)
			if rootCtx.Err() != nil {
				log.Printf("[dispatch] stopped cleanly")
				return
			}
			log.Printf("[dispatch] disconnected (%v); reconnecting in 1s...", err)
			select {
			case <-time.After(time.Second):
			case <-rootCtx.Done():
				return
			}
		}
	}()

	// Give the dispatch worker a moment to establish its outbound connection to Stream
	// before advertising /health as ready.
	time.Sleep(800 * time.Millisecond)

	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if !dispatchStarted.Load() {
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"status":"ok"}`))
	})

	handleToken := func(w http.ResponseWriter, r *http.Request) {
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomUserID()
		}
		tok, err := mintStreamToken(userID, apiSecret, 2*time.Hour)
		if err != nil {
			http.Error(w, `{"error":"failed to mint token"}`, http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tokenResponse{
			APIKey:    apiKey,
			UserID:    userID,
			Token:     tok,
			AgentName: agentName,
		})
	}
	mux.HandleFunc("GET /api/token", handleToken)
	mux.HandleFunc("POST /api/token", handleToken)

	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
			http.Error(w, `{"error":"invalid JSON body"}`, http.StatusBadRequest)
			return
		}
		msg := strings.TrimSpace(req.Message)
		if msg == "" {
			http.Error(w, `{"error":"message is required"}`, http.StatusBadRequest)
			return
		}

		chatCtx, chatCancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer chatCancel()

		session, err := api.Agent(agentName).Sessions.Create(chatCtx, client.SessionOptions{
			Incognito: true,
		})
		if err != nil {
			log.Printf("[chat] create session error: %v", err)
			http.Error(w, `{"error":"failed to start agent session"}`, http.StatusInternalServerError)
			return
		}
		defer func() {
			closeCtx, closeCancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer closeCancel()
			_ = session.Close(closeCtx)
		}()

		if _, err := session.Responses.Create(chatCtx, msg); err != nil {
			log.Printf("[chat] create response error: %v", err)
			http.Error(w, `{"error":"failed to ask agent"}`, http.StatusInternalServerError)
			return
		}

		var deltaBuf strings.Builder
		var finalText string
		events := session.Events()
	loop:
		for {
			select {
			case <-chatCtx.Done():
				log.Printf("[chat] timed out waiting for reply: %v", chatCtx.Err())
				http.Error(w, `{"error":"timed out waiting for reply"}`, http.StatusGatewayTimeout)
				return
			case event, ok := <-events:
				if !ok {
					if finalText == "" {
						finalText = deltaBuf.String()
					}
					break loop
				}
				switch event.Kind {
				case "response_delta":
					deltaBuf.WriteString(event.Text)
				case "responded":
					if !event.PendingWork {
						if strings.TrimSpace(event.Text) != "" {
							finalText = event.Text
						} else {
							finalText = deltaBuf.String()
						}
						break loop
					}
					// Tool call round in progress; clear any intermediate text buffer.
					deltaBuf.Reset()
				case "error":
					log.Printf("[chat] agent error event: %s", event.Error)
					if strings.TrimSpace(finalText) == "" && deltaBuf.Len() == 0 {
						http.Error(w, fmt.Sprintf(`{"error":%q}`, event.Error), http.StatusBadGateway)
						return
					}
					break loop
				}
			}
		}

		reply := strings.TrimSpace(finalText)
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(chatResponse{Reply: reply})
	})

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           corsMiddleware(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-rootCtx.Done()
		shutdownCtx, shutdownCancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer shutdownCancel()
		_ = server.Shutdown(shutdownCtx)
	}()

	log.Printf("[server] Kitebase Support backend listening on :%s (agent=%s, orders=%s)", port, agentName, ordersAPIURL)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}
