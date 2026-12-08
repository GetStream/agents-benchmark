package main

import (
	"context"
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
	"sync"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const agentName = "kitebase-support"

type GetOrderStatusInput struct {
	OrderNumber string `json:"order_number" schema:"The order number to look up, e.g. ORD-1001"`
}

type chatRequest struct {
	Message   string `json:"message"`
	SessionID string `json:"session_id,omitempty"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type managedSession struct {
	mu       sync.Mutex
	session  *client.Session
	lastUsed time.Time
}

type server struct {
	api          *client.Client
	ordersAPIURL string
	httpClient   *http.Client
	toolRegistry *tools.Registry

	mu       sync.Mutex
	sessions map[string]*managedSession
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := strings.TrimRight(os.Getenv("ORDERS_API_URL"), "/")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}

	agentDir := findAgentDir()
	log.Printf("loading Stream Agent from %s", agentDir)

	agent, err := agents.New(agents.Options{
		Name: agentName,
		Dir:  agentDir,
	})
	if err != nil {
		log.Fatalf("agents.New: %v", err)
	}

	syncCtx, syncCancel := context.WithTimeout(ctx, 2*time.Minute)
	cfg, err := agent.Sync(syncCtx)
	syncCancel()
	if err != nil {
		log.Fatalf("agent.Sync: %v", err)
	}
	log.Printf("synced Stream Agent %q (id=%s)", cfg.Name, cfg.Id)

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("client.New: %v", err)
	}

	srv := &server{
		api:          api,
		ordersAPIURL: ordersAPIURL,
		httpClient:   &http.Client{Timeout: 15 * time.Second},
		toolRegistry: tools.NewRegistry(),
		sessions:     make(map[string]*managedSession),
	}

	err = tools.Register(
		srv.toolRegistry,
		"get_order_status",
		"Look up the live status, items, carrier, tracking number, ETA, and status details of a specific Kitebase store order by order_number (e.g. ORD-1001). Call this whenever a customer mentions a specific order number (including checking status, cancelling, returning, changing shipping address, delays, refunds, or verifying whether an order exists). Do not call when no specific order number is mentioned.",
		srv.getOrderStatus,
		tools.Timeout(15*time.Second),
	)
	if err != nil {
		log.Fatalf("tools.Register: %v", err)
	}

	go srv.reapIdleSessions(ctx)

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)
	mux.HandleFunc("/chat/", srv.handleChatSession)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = httpServer.Shutdown(shutdownCtx)
		srv.closeAllSessions()
	}()

	log.Printf("Kitebase Support backend listening on :%s (ORDERS_API_URL=%s)", port, ordersAPIURL)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("ListenAndServe: %v", err)
	}
}

func findAgentDir() string {
	if envDir := os.Getenv("AGENT_DIR"); envDir != "" {
		return envDir
	}
	candidates := []string{
		filepath.Join("agents", agentName),
		filepath.Join("..", "agents", agentName),
	}
	for _, c := range candidates {
		if _, err := os.Stat(filepath.Join(c, "agent.yaml")); err == nil {
			abs, err := filepath.Abs(c)
			if err == nil {
				return abs
			}
			return c
		}
	}
	return filepath.Join("agents", agentName)
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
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
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte(`{"status":"ok"}`))
}

func (s *server) handleChatSession(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	sessionID := strings.TrimPrefix(r.URL.Path, "/chat/")
	if sessionID != "" {
		s.deleteSession(sessionID)
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	var req chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		writeJSONError(w, http.StatusBadRequest, "message is required")
		return
	}

	reqCtx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	var (
		reply string
		err   error
	)
	if req.SessionID == "" {
		reply, err = s.askEphemeral(reqCtx, msg)
	} else {
		reply, err = s.askPersistent(reqCtx, req.SessionID, msg)
	}
	if err != nil {
		log.Printf("chat error (session=%q): %v", req.SessionID, err)
		writeJSONError(w, http.StatusInternalServerError, err.Error())
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(chatResponse{Reply: strings.TrimSpace(reply)})
}

func (s *server) createSession(ctx context.Context) (*client.Session, error) {
	var lastErr error
	for attempt := 1; attempt <= 5; attempt++ {
		dialCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		session, err := s.api.Agent(agentName).Sessions.Create(dialCtx, client.SessionOptions{
			Incognito: true,
			Tools:     s.toolRegistry,
		})
		cancel()
		if err == nil {
			return session, nil
		}
		lastErr = err
		if ctx.Err() != nil {
			break
		}
		log.Printf("createSession attempt %d/5 failed: %v; retrying", attempt, err)
		select {
		case <-ctx.Done():
			return nil, ctx.Err()
		case <-time.After(time.Duration(attempt) * 250 * time.Millisecond):
		}
	}
	return nil, lastErr
}

func closeSessionAsync(session *client.Session) {
	if session == nil {
		return
	}
	go func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()
}

func (s *server) askEphemeral(ctx context.Context, message string) (string, error) {
	var lastErr error
	for attempt := 1; attempt <= 5; attempt++ {
		attemptCtx, cancel := context.WithTimeout(ctx, 40*time.Second)
		reply, err := s.askEphemeralOnce(attemptCtx, message)
		cancel()
		if err == nil && strings.TrimSpace(reply) != "" {
			return reply, nil
		}
		if err == nil {
			err = errors.New("empty reply from agent")
		}
		lastErr = err
		if ctx.Err() != nil {
			break
		}
		log.Printf("ephemeral chat attempt %d/5 failed: %v; retrying", attempt, err)
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(time.Duration(attempt) * 350 * time.Millisecond):
		}
	}
	return "", lastErr
}

func (s *server) askEphemeralOnce(ctx context.Context, message string) (string, error) {
	session, err := s.createSession(ctx)
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	defer closeSessionAsync(session)

	return askSession(ctx, session, message)
}

func (s *server) askPersistent(ctx context.Context, sessionID, message string) (string, error) {
	ms := s.getOrCreateManagedSession(sessionID)
	ms.mu.Lock()
	defer ms.mu.Unlock()

	var lastErr error
	for attempt := 1; attempt <= 5; attempt++ {
		attemptCtx, cancel := context.WithTimeout(ctx, 40*time.Second)
		if ms.session == nil {
			sess, err := s.createSession(attemptCtx)
			if err != nil {
				cancel()
				lastErr = fmt.Errorf("create session: %w", err)
				if ctx.Err() != nil {
					break
				}
				continue
			}
			ms.session = sess
		}
		ms.lastUsed = time.Now()

		reply, err := askSession(attemptCtx, ms.session, message)
		cancel()
		if err == nil && strings.TrimSpace(reply) != "" {
			return reply, nil
		}
		if err == nil {
			err = errors.New("empty reply from agent")
		}
		lastErr = err
		log.Printf("persistent chat (session=%q) attempt %d/5 failed: %v; recreating session", sessionID, attempt, err)

		closeSessionAsync(ms.session)
		ms.session = nil

		if ctx.Err() != nil {
			break
		}
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(time.Duration(attempt) * 350 * time.Millisecond):
		}
	}
	return "", lastErr
}

func (s *server) getOrCreateManagedSession(id string) *managedSession {
	s.mu.Lock()
	defer s.mu.Unlock()
	if ms, ok := s.sessions[id]; ok {
		return ms
	}
	ms := &managedSession{lastUsed: time.Now()}
	s.sessions[id] = ms
	return ms
}

func (s *server) deleteSession(id string) {
	s.mu.Lock()
	ms, ok := s.sessions[id]
	if ok {
		delete(s.sessions, id)
	}
	s.mu.Unlock()
	if !ok {
		return
	}
	ms.mu.Lock()
	defer ms.mu.Unlock()
	if ms.session != nil {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		_ = ms.session.Close(closeCtx)
		cancel()
		ms.session = nil
	}
}

func (s *server) closeAllSessions() {
	s.mu.Lock()
	all := make([]*managedSession, 0, len(s.sessions))
	for id, ms := range s.sessions {
		all = append(all, ms)
		delete(s.sessions, id)
	}
	s.mu.Unlock()

	for _, ms := range all {
		ms.mu.Lock()
		if ms.session != nil {
			closeCtx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			_ = ms.session.Close(closeCtx)
			cancel()
			ms.session = nil
		}
		ms.mu.Unlock()
	}
}

func (s *server) reapIdleSessions(ctx context.Context) {
	ticker := time.NewTicker(2 * time.Minute)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			cutoff := time.Now().Add(-15 * time.Minute)
			var expired []string
			s.mu.Lock()
			for id, ms := range s.sessions {
				if ms.mu.TryLock() {
					if ms.lastUsed.Before(cutoff) {
						expired = append(expired, id)
					}
					ms.mu.Unlock()
				}
			}
			s.mu.Unlock()
			for _, id := range expired {
				s.deleteSession(id)
			}
		}
	}
}

func askSession(ctx context.Context, session *client.Session, text string) (string, error) {
	createCtx, createCancel := context.WithTimeout(ctx, 10*time.Second)
	_, err := session.Responses.Create(createCtx, text)
	createCancel()
	if err != nil {
		return "", fmt.Errorf("responses.create: %w", err)
	}

	var answer strings.Builder
	events := session.Events()
	for {
		select {
		case <-ctx.Done():
			return "", fmt.Errorf("waiting for response (partial=%d chars): %w", answer.Len(), ctx.Err())
		case event, ok := <-events:
			if !ok {
				if answer.Len() > 0 {
					return answer.String(), nil
				}
				return "", errors.New("session event stream closed before response completed")
			}
			switch event.Kind {
			case "response_delta":
				answer.WriteString(event.Text)
			case "error":
				return "", fmt.Errorf("agent error: %s", event.Error)
			case "responded":
				if !event.PendingWork {
					if strings.TrimSpace(event.Text) != "" {
						return event.Text, nil
					}
					return answer.String(), nil
				}
			}
		}
	}
}

func (s *server) getOrderStatus(ctx context.Context, in GetOrderStatusInput) (any, error) {
	orderID := strings.ToUpper(strings.TrimPrefix(strings.TrimSpace(in.OrderNumber), "#"))
	if orderID == "" {
		return map[string]any{"error": "order_not_found"}, nil
	}

	endpoint := fmt.Sprintf("%s/orders/%s", s.ordersAPIURL, url.PathEscape(orderID))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("calling orders API: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, fmt.Errorf("reading orders API response: %w", err)
	}

	if resp.StatusCode == http.StatusNotFound {
		return map[string]any{"error": "order_not_found"}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("orders API returned %s: %s", resp.Status, strings.TrimSpace(string(body)))
	}

	var order map[string]any
	if err := json.Unmarshal(body, &order); err != nil {
		return nil, fmt.Errorf("decoding order JSON: %w", err)
	}
	// Privacy rule (knowledge/order-tracking.md): never reveal customer email, name, or shipping address.
	delete(order, "customer_email")
	delete(order, "customer_name")
	delete(order, "shipping_address")
	return order, nil
}

func writeJSONError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": msg})
}
