package main

import (
	"bufio"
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
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/GetStream/stream-agents-go/client"
	"github.com/GetStream/stream-agents-go/stream"
	"github.com/GetStream/stream-agents-go/tools"
)

const defaultAgentName = "kitebase-support-s12"

type OrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order number to look up, such as ORD-1001"`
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

type server struct {
	api          *client.Client
	apiKey       string
	agentName    string
	ordersAPIURL string
	httpClient   *http.Client
	toolRegistry *tools.Registry
}

func loadDotEnvIfUnset(paths ...string) {
	for _, p := range paths {
		f, err := os.Open(p)
		if err != nil {
			continue
		}
		scanner := bufio.NewScanner(f)
		for scanner.Scan() {
			line := strings.TrimSpace(scanner.Text())
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			k, v, ok := strings.Cut(line, "=")
			if !ok {
				continue
			}
			k = strings.TrimSpace(k)
			v = strings.TrimSpace(v)
			v = strings.Trim(v, `"'`)
			if k != "" && os.Getenv(k) == "" {
				_ = os.Setenv(k, v)
			}
		}
		_ = f.Close()
		return
	}
}

func (s *server) fetchOrder(ctx context.Context, rawOrderID string) (int, []byte, error) {
	orderID := strings.ToUpper(strings.TrimSpace(rawOrderID))
	if orderID == "" {
		return http.StatusNotFound, []byte(`{"error":"order_not_found"}`), nil
	}
	base := strings.TrimRight(s.ordersAPIURL, "/")
	endpoint := base + "/orders/" + url.PathEscape(orderID)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return 0, nil, err
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		return 0, nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return 0, nil, err
	}
	return resp.StatusCode, body, nil
}

func (s *server) getOrderStatusTool(ctx context.Context, in OrderStatusInput) (any, error) {
	status, body, err := s.fetchOrder(ctx, in.OrderID)
	if err != nil {
		return nil, fmt.Errorf("could not reach the orders service right now")
	}
	if status == http.StatusNotFound {
		return map[string]any{"error": "order_not_found"}, nil
	}
	if status != http.StatusOK {
		return nil, fmt.Errorf("orders service returned status %d", status)
	}
	var payload any
	if err := json.Unmarshal(body, &payload); err != nil {
		return string(body), nil
	}
	return payload, nil
}

func randomUserID() string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("kitebase-user-%d", time.Now().UnixNano())
	}
	return "kitebase-user-" + hex.EncodeToString(b[:])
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

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleToken(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	userID := strings.TrimSpace(r.URL.Query().Get("user_id"))
	if userID == "" {
		userID = randomUserID()
	}
	token, err := s.api.CreateUserToken(userID, client.UserTokenOptions{
		Validity: 2 * time.Hour,
	})
	if err != nil {
		log.Printf("token error: %v", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to mint token"})
		return
	}
	writeJSON(w, http.StatusOK, tokenResponse{
		APIKey:    s.apiKey,
		UserID:    userID,
		Token:     token,
		AgentName: s.agentName,
	})
}

func (s *server) handleOrderLookup(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	orderID := strings.TrimPrefix(r.URL.Path, "/api/orders/")
	status, body, err := s.fetchOrder(r.Context(), orderID)
	if err != nil {
		log.Printf("order lookup error for %q: %v", orderID, err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "orders_api_unavailable"})
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_, _ = w.Write(body)
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	var req chatRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid json"})
		return
	}
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	session, err := s.api.Agent(s.agentName).Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
		Tools:     s.toolRegistry,
	})
	if err != nil {
		log.Printf("create session error: %v", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to create session"})
		return
	}
	defer func() {
		closeCtx, closeCancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer closeCancel()
		_ = session.Close(closeCtx)
	}()

	resp, err := session.Responses.Create(ctx, msg)
	if err != nil {
		log.Printf("create response error: %v", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to create response"})
		return
	}

	reply, err := resp.Text(ctx)
	if err != nil {
		log.Printf("read response error: %v", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to read reply"})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: strings.TrimSpace(reply)})
}

func main() {
	exeDir := "."
	if exe, err := os.Executable(); err == nil {
		exeDir = filepath.Dir(exe)
	}
	loadDotEnvIfUnset(".env", "../.env", filepath.Join(exeDir, ".env"), filepath.Join(exeDir, "..", ".env"))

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
		agentName = defaultAgentName
	}
	apiKey := strings.TrimSpace(os.Getenv("STREAM_API_KEY"))
	if apiKey == "" || strings.TrimSpace(os.Getenv("STREAM_API_SECRET")) == "" {
		log.Fatal("STREAM_API_KEY and STREAM_API_SECRET must be set")
	}

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("init stream agents client: %v", err)
	}

	srv := &server{
		api:          api,
		apiKey:       apiKey,
		agentName:    agentName,
		ordersAPIURL: ordersAPIURL,
		httpClient: &http.Client{
			Timeout: 15 * time.Second,
		},
		toolRegistry: tools.NewRegistry(),
	}

	if err := tools.Register(
		srv.toolRegistry,
		"get_order_status",
		"Look up the live status, items, carrier, tracking number, and ETA of a specific Kitebase store order by order_id (for example ORD-1001). Only call this when the customer asks about a specific order.",
		srv.getOrderStatusTool,
	); err != nil {
		log.Fatalf("register get_order_status tool: %v", err)
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)
	mux.HandleFunc("/api/token", srv.handleToken)
	mux.HandleFunc("/api/orders/", srv.handleOrderLookup)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 15 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("kitebase-server listening on :%s (agent=%s, orders_api=%s)", port, agentName, ordersAPIURL)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("http server error: %v", err)
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(shutdownCtx)
}
