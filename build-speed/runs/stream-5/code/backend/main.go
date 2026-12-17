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
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/acceleration"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const defaultAgentName = "kitebase-support-stream-5"

type GetOrderStatusInput struct {
	OrderID string `json:"order_id" jsonschema:"description=The Kitebase store order ID to look up (for example ORD-1001)"`
}

type chatRequest struct {
	Message   string `json:"message"`
	SessionID string `json:"session_id,omitempty"`
}

type chatResponse struct {
	Reply     string `json:"reply"`
	SessionID string `json:"session_id,omitempty"`
}

type errorResponse struct {
	Error string `json:"error"`
}

type managedSession struct {
	mu       sync.Mutex
	session  *client.Session
	lastUsed time.Time
}

type server struct {
	api          *client.Client
	agentName    string
	ordersAPIURL string
	httpClient   *http.Client

	mu       sync.Mutex
	sessions map[string]*managedSession
}

func newServer(api *client.Client, agentName, ordersAPIURL string) *server {
	s := &server{
		api:          api,
		agentName:    agentName,
		ordersAPIURL: strings.TrimRight(ordersAPIURL, "/"),
		httpClient: &http.Client{
			Timeout: 15 * time.Second,
		},
		sessions: make(map[string]*managedSession),
	}
	go s.reapIdleSessions()
	return s
}

func (s *server) reapIdleSessions() {
	ticker := time.NewTicker(2 * time.Minute)
	defer ticker.Stop()
	for range ticker.C {
		cutoff := time.Now().Add(-15 * time.Minute)
		var expired []*managedSession

		s.mu.Lock()
		for id, ms := range s.sessions {
			if ms.mu.TryLock() {
				if ms.lastUsed.Before(cutoff) {
					delete(s.sessions, id)
					expired = append(expired, ms)
				}
				ms.mu.Unlock()
			}
		}
		s.mu.Unlock()

		for _, ms := range expired {
			closeSessionAsync(ms.session)
		}
	}
}

func closeSessionAsync(session *client.Session) {
	if session == nil {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(ctx)
	}()
}

func (s *server) buildToolRegistry() (*tools.Registry, error) {
	reg := tools.NewRegistry()
	err := tools.Register(
		reg,
		"get_order_status",
		"Look up the status, items, carrier, tracking number, and ETA of a specific Kitebase store order by its order_id (for example ORD-1001). Only call this tool when the user asks about a specific order.",
		s.getOrderStatus,
	)
	if err != nil {
		return nil, err
	}
	return reg, nil
}

func (s *server) getOrderStatus(ctx context.Context, in GetOrderStatusInput) (any, error) {
	orderID := strings.TrimSpace(in.OrderID)
	if orderID == "" {
		return map[string]any{"error": "order_not_found"}, nil
	}
	if s.ordersAPIURL == "" {
		return nil, errors.New("orders API is not configured")
	}

	endpoint := s.ordersAPIURL + "/orders/" + url.PathEscape(orderID)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, fmt.Errorf("failed to build order lookup request: %w", err)
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("failed to reach orders API: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, fmt.Errorf("failed to read orders API response: %w", err)
	}

	if resp.StatusCode == http.StatusNotFound {
		return map[string]any{"error": "order_not_found"}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("orders API returned status %d", resp.StatusCode)
	}

	var result map[string]any
	if err := json.Unmarshal(body, &result); err != nil {
		return string(body), nil
	}
	return result, nil
}

func (s *server) createAgentSession(ctx context.Context) (*client.Session, error) {
	reg, err := s.buildToolRegistry()
	if err != nil {
		return nil, fmt.Errorf("registering tools: %w", err)
	}
	createCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	agent := s.api.Agent(s.agentName)
	session, err := agent.Sessions.Create(createCtx, client.SessionOptions{
		Incognito: true,
		Tools:     reg,
	})
	if err != nil {
		return nil, fmt.Errorf("creating agent session: %w", err)
	}
	return session, nil
}

func (s *server) askSession(ctx context.Context, session *client.Session, message string) (string, error) {
	events := session.Events()
drain:
	for {
		select {
		case _, ok := <-events:
			if !ok {
				return "", errors.New("agent session closed unexpectedly")
			}
		default:
			break drain
		}
	}

	askCtx, askCancel := context.WithTimeout(ctx, 25*time.Second)
	turn, err := session.Responses.Create(askCtx, message)
	askCancel()
	if err != nil {
		return "", fmt.Errorf("creating response: %w", err)
	}

	var deltaBuf strings.Builder
	var respondedText string

	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				return "", errors.New("agent session event stream closed")
			}
			switch event.Kind {
			case "response_delta":
				deltaBuf.WriteString(event.Text)
			case "responded":
				if event.Text != "" {
					respondedText = event.Text
				}
				if !event.PendingWork {
					reply := strings.TrimSpace(respondedText)
					if reply == "" {
						reply = s.extractReplyFromTurn(ctx, turn)
					}
					if reply == "" {
						reply = strings.TrimSpace(deltaBuf.String())
					}
					return reply, nil
				}
				deltaBuf.Reset()
				respondedText = ""
			case "error":
				msg := event.Error
				if msg == "" {
					msg = "agent returned an error"
				}
				return "", errors.New(msg)
			case "left":
				reply := strings.TrimSpace(respondedText)
				if reply == "" {
					reply = s.extractReplyFromTurn(ctx, turn)
				}
				if reply == "" {
					reply = strings.TrimSpace(deltaBuf.String())
				}
				if reply != "" {
					return reply, nil
				}
				return "", errors.New("agent session ended before replying")
			}
		}
	}
}

func (s *server) extractReplyFromTurn(ctx context.Context, turn *client.AgentResponse) string {
	if turn == nil || turn.ID() == "" {
		return ""
	}
	itemCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	items, err := turn.Items.All(itemCtx)
	if err != nil {
		return ""
	}
	var parts []string
	for _, item := range items {
		if item.Kind == acceleration.AgentResponseItemKindAnswer && item.Text != nil && strings.TrimSpace(*item.Text) != "" {
			parts = append(parts, *item.Text)
		}
	}
	return strings.TrimSpace(strings.Join(parts, "\n\n"))
}

func (s *server) askStatelessWithRetry(ctx context.Context, message string) (string, string, error) {
	var lastErr error
	const maxAttempts = 5
	for attempt := 1; attempt <= maxAttempts; attempt++ {
		session, err := s.createAgentSession(ctx)
		if err != nil {
			lastErr = err
			log.Printf("attempt %d: createAgentSession failed: %v", attempt, err)
			if attempt < maxAttempts {
				select {
				case <-ctx.Done():
					return "", "", ctx.Err()
				case <-time.After(300 * time.Millisecond):
				}
			}
			continue
		}

		reply, err := s.askSession(ctx, session, message)
		sessionID := session.ID()
		closeSessionAsync(session)
		if err == nil && reply != "" {
			return reply, sessionID, nil
		}
		if err != nil {
			lastErr = err
			log.Printf("attempt %d: askSession(%s) failed: %v", attempt, sessionID, err)
		} else {
			lastErr = errors.New("empty reply from agent")
			log.Printf("attempt %d: askSession(%s) returned empty reply", attempt, sessionID)
		}
		if attempt < maxAttempts {
			select {
			case <-ctx.Done():
				return "", "", ctx.Err()
			case <-time.After(300 * time.Millisecond):
			}
		}
	}
	return "", "", lastErr
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	var req chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid JSON body"})
		return
	}
	message := strings.TrimSpace(req.Message)
	if message == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	// Stateless mode (acceptance POST /chat without session_id):
	// Each request is a brand-new conversation.
	if req.SessionID == "" {
		reply, sessionID, err := s.askStatelessWithRetry(ctx, message)
		if err != nil {
			log.Printf("stateless chat failed: %v", err)
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to get agent reply"})
			return
		}
		writeJSON(w, http.StatusOK, chatResponse{
			Reply:     reply,
			SessionID: sessionID,
		})
		return
	}

	// Stateful multi-turn mode (used by Web and iOS apps):
	// Try existing session once; if it fails (e.g. expired/dropped node), retry on a fresh session.
	var lastErr error
	requestedID := req.SessionID
	for attempt := 1; attempt <= 4; attempt++ {
		ms, sessionID, err := s.getOrCreateManagedSession(ctx, requestedID)
		if err != nil {
			lastErr = err
			log.Printf("managed attempt %d: create session failed: %v", attempt, err)
			requestedID = "new"
			select {
			case <-ctx.Done():
				break
			case <-time.After(300 * time.Millisecond):
			}
			continue
		}

		ms.mu.Lock()
		ms.lastUsed = time.Now()
		reply, err := s.askSession(ctx, ms.session, message)
		ms.mu.Unlock()

		if err == nil && reply != "" {
			writeJSON(w, http.StatusOK, chatResponse{
				Reply:     reply,
				SessionID: sessionID,
			})
			return
		}

		if err != nil {
			lastErr = err
			log.Printf("managed attempt %d: askSession(%s) failed: %v", attempt, sessionID, err)
		} else {
			lastErr = errors.New("empty reply from agent")
		}

		// Drop broken session and retry on a fresh session.
		s.mu.Lock()
		delete(s.sessions, sessionID)
		s.mu.Unlock()
		closeSessionAsync(ms.session)
		requestedID = "new"
		select {
		case <-ctx.Done():
			break
		case <-time.After(300 * time.Millisecond):
		}
	}

	log.Printf("managed chat failed: %v", lastErr)
	writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to get agent reply"})
}

func (s *server) getOrCreateManagedSession(ctx context.Context, requestedID string) (*managedSession, string, error) {
	if requestedID != "new" {
		s.mu.Lock()
		ms, ok := s.sessions[requestedID]
		s.mu.Unlock()
		if ok {
			return ms, requestedID, nil
		}
	}

	session, err := s.createAgentSession(ctx)
	if err != nil {
		return nil, "", err
	}
	id := session.ID()
	ms := &managedSession{
		session:  session,
		lastUsed: time.Now(),
	}
	s.mu.Lock()
	s.sessions[id] = ms
	s.mu.Unlock()
	return ms, id, nil
}

func (s *server) handleDeleteSession(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}
	id := strings.TrimPrefix(r.URL.Path, "/sessions/")
	id = strings.TrimSpace(id)
	if id == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "session id required"})
		return
	}

	s.mu.Lock()
	ms, ok := s.sessions[id]
	if ok {
		delete(s.sessions, id)
	}
	s.mu.Unlock()

	if ok {
		closeSessionAsync(ms.session)
	}
	w.WriteHeader(http.StatusNoContent)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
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

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := os.Getenv("ORDERS_API_URL")
	agentName := os.Getenv("STREAM_AGENT_NAME")
	if agentName == "" {
		agentName = defaultAgentName
	}

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("failed to initialize Stream Agents client: %v", err)
	}

	srv := newServer(api, agentName, ordersAPIURL)

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)
	mux.HandleFunc("/sessions/", srv.handleDeleteSession)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		sigCh := make(chan os.Signal, 1)
		signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
		<-sigCh
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = httpServer.Shutdown(ctx)
	}()

	log.Printf("Kitebase Support backend listening on :%s (agent=%s, orders_api=%s)", port, agentName, ordersAPIURL)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}
