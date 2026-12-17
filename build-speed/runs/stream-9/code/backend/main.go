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

type OrderStatusArgs struct {
	OrderID string `json:"order_id" schema:"The Kitebase store order ID, for example ORD-1001"`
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

func mintUserToken(apiSecret, userID string, ttl time.Duration) (string, error) {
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
	unsigned := enc.EncodeToString(headerJSON) + "." + enc.EncodeToString(payloadJSON)

	mac := hmac.New(sha256.New, []byte(apiSecret))
	mac.Write([]byte(unsigned))
	sig := enc.EncodeToString(mac.Sum(nil))

	return unsigned + "." + sig, nil
}

func randomUserID(prefix string) string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("%s-%d", prefix, time.Now().UnixNano())
	}
	return prefix + "-" + hex.EncodeToString(b[:])
}

func newOrderLookup(ordersBaseURL string) func(context.Context, OrderStatusArgs) (any, error) {
	httpClient := &http.Client{Timeout: 15 * time.Second}
	baseURL := strings.TrimRight(ordersBaseURL, "/")

	return func(ctx context.Context, in OrderStatusArgs) (any, error) {
		orderID := strings.TrimSpace(in.OrderID)
		if orderID == "" {
			return map[string]any{"error": "missing_order_id"}, nil
		}

		endpoint := baseURL + "/orders/" + url.PathEscape(orderID)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("failed to build order lookup request")
		}

		resp, err := httpClient.Do(req)
		if err != nil {
			log.Printf("order lookup error for %s: %v", orderID, err)
			return nil, fmt.Errorf("unable to reach the orders service right now")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return nil, fmt.Errorf("unable to read order lookup response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"error":    "order_not_found",
				"order_id": orderID,
			}, nil
		}

		if resp.StatusCode != http.StatusOK {
			log.Printf("orders API returned %d for %s: %s", resp.StatusCode, orderID, string(body))
			return nil, fmt.Errorf("orders service returned an error (%d)", resp.StatusCode)
		}

		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, fmt.Errorf("invalid order data returned by orders service")
		}

		// Enforce order privacy policy: never expose customer PII to the model or user.
		delete(order, "customer_email")
		delete(order, "email")
		delete(order, "customer_name")
		delete(order, "name")
		delete(order, "shipping_address")
		delete(order, "address")

		return order, nil
	}
}

func askAgent(ctx context.Context, api *client.Client, agentName, message string) (string, error) {
	turnCtx, cancel := context.WithTimeout(ctx, 120*time.Second)
	defer cancel()

	session, err := api.Agent(agentName).Sessions.Create(turnCtx, client.SessionOptions{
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

	if _, err := session.Responses.Create(turnCtx, message); err != nil {
		return "", fmt.Errorf("create response: %w", err)
	}

	var deltaBuf strings.Builder
	var lastResponded string

	for {
		select {
		case <-turnCtx.Done():
			return "", fmt.Errorf("timed out waiting for agent reply: %w", turnCtx.Err())
		case ev, ok := <-session.Events():
			if !ok {
				if strings.TrimSpace(lastResponded) != "" {
					return strings.TrimSpace(lastResponded), nil
				}
				if strings.TrimSpace(deltaBuf.String()) != "" {
					return strings.TrimSpace(deltaBuf.String()), nil
				}
				return "", errors.New("session closed before agent replied")
			}

			switch ev.Kind {
			case "response_delta":
				deltaBuf.WriteString(ev.Text)
			case "responded":
				if ev.Text != "" {
					lastResponded = ev.Text
				}
				if !ev.PendingWork {
					reply := strings.TrimSpace(lastResponded)
					if reply == "" {
						reply = strings.TrimSpace(deltaBuf.String())
					}
					return reply, nil
				}
				// Intermediate responded event while tool/work is still pending: reset delta buffer for final answer.
				deltaBuf.Reset()
			case "error":
				errMsg := ev.Error
				if errMsg == "" {
					errMsg = "agent returned an error"
				}
				return "", errors.New(errMsg)
			}
		}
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

	api, err := client.New(stream.Backend{
		APIKey:    apiKey,
		APISecret: apiSecret,
	})
	if err != nil {
		log.Fatalf("init stream client: %v", err)
	}

	if err := tools.Register(
		api.Tools(),
		"get_order_status",
		"Look up the status, items, carrier, tracking number, estimated delivery date, and status detail for a specific Kitebase store order by its order ID (for example ORD-1001). Use only when the customer asks about a specific order.",
		newOrderLookup(ordersAPIURL),
	); err != nil {
		log.Fatalf("register get_order_status tool: %v", err)
	}

	dispatch, err := stream.NewDispatch(stream.DispatchOptions{
		Backend: api.Backend(),
	})
	if err != nil {
		log.Fatalf("init dispatch worker: %v", err)
	}
	dispatch.Host(api, 0)

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	go func() {
		for {
			if ctx.Err() != nil {
				return
			}
			log.Printf("starting Stream Agents tool dispatch worker (ORDERS_API_URL=%s)", ordersAPIURL)
			if err := dispatch.Run(ctx); err != nil && ctx.Err() == nil {
				log.Printf("dispatch worker exited with error: %v; restarting in 2s", err)
				select {
				case <-ctx.Done():
					return
				case <-time.After(2 * time.Second):
				}
			}
		}
	}()

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		if dispatch.WorkerID() == "" {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusServiceUnavailable)
			_ = json.NewEncoder(w).Encode(map[string]string{"status": "starting"})
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(map[string]string{
			"status":    "ok",
			"worker_id": dispatch.WorkerID(),
		})
	})

	mux.HandleFunc("/api/agent-token", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
		if userID == "" {
			userID = randomUserID("customer")
		}
		tok, err := mintUserToken(apiSecret, userID, 2*time.Hour)
		if err != nil {
			http.Error(w, "failed to mint token", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tokenResponse{
			APIKey:    apiKey,
			UserID:    userID,
			Token:     tok,
			AgentName: agentName,
		})
	})

	mux.HandleFunc("/chat", func(w http.ResponseWriter, r *http.Request) {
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

		reply, err := askAgent(r.Context(), api, agentName, msg)
		if err != nil {
			log.Printf("chat error for %q: %v", msg, err)
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusInternalServerError)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
			return
		}

		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(chatResponse{Reply: reply})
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

	log.Printf("Kitebase Support backend listening on :%s (agent=%s)", port, agentName)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("http server error: %v", err)
	}
}
