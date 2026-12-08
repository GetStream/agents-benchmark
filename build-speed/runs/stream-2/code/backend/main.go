package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const (
	agentName        = "kitebase-support"
	sessionIdleTTL   = 20 * time.Minute
	turnTimeout      = 120 * time.Second
	ordersHTTPTimeout = 10 * time.Second
)

type GetOrderStatusInput struct {
	OrderNumber string `json:"order_number" schema:"The Kitebase store order number to look up, e.g. ORD-1001"`
}

type chatRequest struct {
	Message   string `json:"message"`
	SessionID string `json:"session_id,omitempty"`
}

type chatResponse struct {
	Reply     string `json:"reply"`
	SessionID string `json:"session_id,omitempty"`
}

type managedSession struct {
	mu       sync.Mutex
	session  *client.Session
	lastUsed time.Time
}

type server struct {
	api          *client.Client
	toolRegistry *tools.Registry
	ordersAPIURL string
	httpClient   *http.Client
	ready        atomic.Bool
	logger       *slog.Logger

	sessionsMu sync.Mutex
	sessions   map[string]*managedSession
}

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	rootDir := findProjectRoot()
	loadDotEnv(filepath.Join(rootDir, ".env"))

	port := getenvDefault("PORT", "21023")
	ordersAPIURL := strings.TrimRight(getenvDefault("ORDERS_API_URL", "http://127.0.0.1:8090"), "/")
	agentDir := getenvDefault("AGENT_DIR", filepath.Join(rootDir, "agents", agentName))

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	srv := &server{
		ordersAPIURL: ordersAPIURL,
		httpClient:   &http.Client{Timeout: ordersHTTPTimeout},
		logger:       logger,
		sessions:     make(map[string]*managedSession),
	}

	if err := srv.initAgent(ctx, agentDir); err != nil {
		logger.Error("failed to initialize Stream agent", "error", err)
		os.Exit(1)
	}
	srv.ready.Store(true)
	logger.Info("Kitebase Support backend ready", "port", port, "orders_api_url", ordersAPIURL, "agent_dir", agentDir)

	go srv.reapIdleSessions(ctx)

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           corsMiddleware(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case <-ctx.Done():
		logger.Info("shutting down backend")
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = httpServer.Shutdown(shutdownCtx)
		srv.closeAllSessions(shutdownCtx)
	case err := <-errCh:
		if err != nil {
			logger.Error("http server failed", "error", err)
			os.Exit(1)
		}
	}
}

func (s *server) initAgent(ctx context.Context, agentDir string) error {
	agent, err := agents.New(agents.Options{
		Name:   agentName,
		Dir:    agentDir,
		Logger: s.logger,
	})
	if err != nil {
		return fmt.Errorf("loading agent directory %s: %w", agentDir, err)
	}

	syncCtx, cancel := context.WithTimeout(ctx, 90*time.Second)
	defer cancel()
	cfg, err := agent.Sync(syncCtx)
	if err != nil {
		return fmt.Errorf("syncing agent %s: %w", agentName, err)
	}
	s.logger.Info("synced Stream agent", "name", cfg.Name, "id", cfg.Id)

	api, err := client.New(stream.Backend{})
	if err != nil {
		return fmt.Errorf("creating Stream client: %w", err)
	}
	s.api = api

	reg := tools.NewRegistry()
	err = tools.Register(
		reg,
		"get_order_status",
		"Look up the status, items, carrier, tracking number, estimated delivery date, and status details for a specific Kitebase store order ID (e.g. ORD-1001). Only call this tool when the customer asks about a specific order.",
		s.getOrderStatus,
	)
	if err != nil {
		return fmt.Errorf("registering get_order_status tool: %w", err)
	}
	s.toolRegistry = reg
	return nil
}

func normalizeOrderID(raw string) string {
	s := strings.ToUpper(strings.TrimSpace(raw))
	s = strings.TrimPrefix(s, "#")
	s = strings.TrimSpace(s)
	if s == "" {
		return ""
	}
	// Normalize "ORD 1001" or "ORD_1001" -> "ORD-1001"
	if strings.HasPrefix(s, "ORD ") || strings.HasPrefix(s, "ORD_") {
		s = "ORD-" + strings.TrimSpace(s[4:])
	}
	// Normalize bare digits like "1002" -> "ORD-1002"
	allDigits := true
	for _, r := range s {
		if r < '0' || r > '9' {
			allDigits = false
			break
		}
	}
	if allDigits {
		return "ORD-" + s
	}
	return s
}

func (s *server) getOrderStatus(ctx context.Context, in GetOrderStatusInput) (any, error) {
	orderID := normalizeOrderID(in.OrderNumber)
	if orderID == "" {
		return map[string]any{"error": "order_not_found"}, nil
	}

	endpoint := fmt.Sprintf("%s/orders/%s", s.ordersAPIURL, url.PathEscape(orderID))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, fmt.Errorf("building orders request: %w", err)
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("calling orders API: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, fmt.Errorf("reading orders response: %w", err)
	}

	if resp.StatusCode == http.StatusNotFound {
		return map[string]any{"error": "order_not_found"}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("orders API returned status %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
	}

	var order map[string]any
	if err := json.Unmarshal(body, &order); err != nil {
		return nil, fmt.Errorf("decoding order response: %w", err)
	}

	// Enforce Kitebase privacy policy: never expose customer PII to the model.
	delete(order, "customer_email")
	delete(order, "email")
	delete(order, "customer_name")
	delete(order, "name")
	delete(order, "shipping_address")

	return order, nil
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !s.ready.Load() {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !s.ready.Load() {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "service starting"})
		return
	}

	var req chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid JSON request body"})
		return
	}
	req.Message = strings.TrimSpace(req.Message)
	req.SessionID = strings.TrimSpace(req.SessionID)
	if req.Message == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), turnTimeout)
	defer cancel()

	var (
		reply string
		err   error
	)
	if req.SessionID == "" {
		reply, err = s.askOneShot(ctx, req.Message)
	} else {
		reply, err = s.askInSession(ctx, req.SessionID, req.Message)
	}
	if err != nil {
		s.logger.Error("chat turn failed", "session_id", req.SessionID, "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": err.Error()})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{
		Reply:     reply,
		SessionID: req.SessionID,
	})
}

func (s *server) newAgentSession(ctx context.Context) (*client.Session, error) {
	return s.api.Agent(agentName).Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
		Tools:     s.toolRegistry,
		Logger:    s.logger,
	})
}

func (s *server) askOneShot(ctx context.Context, message string) (string, error) {
	session, err := s.newAgentSession(ctx)
	if err != nil {
		return "", fmt.Errorf("creating session: %w", err)
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()

	return askSession(ctx, session, message)
}

func (s *server) askInSession(ctx context.Context, sessionID, message string) (string, error) {
	s.sessionsMu.Lock()
	ms, ok := s.sessions[sessionID]
	if !ok {
		ms = &managedSession{lastUsed: time.Now()}
		s.sessions[sessionID] = ms
	}
	s.sessionsMu.Unlock()

	ms.mu.Lock()
	defer ms.mu.Unlock()
	ms.lastUsed = time.Now()

	if ms.session == nil {
		sess, err := s.newAgentSession(ctx)
		if err != nil {
			return "", fmt.Errorf("creating session: %w", err)
		}
		ms.session = sess
	}

	reply, err := askSession(ctx, ms.session, message)
	if err != nil {
		// If the session socket dropped, close and recreate once.
		closeCtx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		_ = ms.session.Close(closeCtx)
		cancel()
		ms.session = nil

		sess, recreateErr := s.newAgentSession(ctx)
		if recreateErr != nil {
			return "", err
		}
		ms.session = sess
		reply, err = askSession(ctx, ms.session, message)
		if err != nil {
			return "", err
		}
	}
	ms.lastUsed = time.Now()
	return reply, nil
}

var numericDashRe = regexp.MustCompile(`(\d)[\x{2013}\x{2014}](\d)`)

func normalizeReply(s string) string {
	s = strings.TrimSpace(s)
	return numericDashRe.ReplaceAllString(s, "$1-$2")
}

func askSession(ctx context.Context, session *client.Session, message string) (string, error) {
	if _, err := session.Responses.Create(ctx, message); err != nil {
		return "", fmt.Errorf("creating response: %w", err)
	}

	debug := os.Getenv("DEBUG_EVENTS") == "1"
	var answer strings.Builder
	events := session.Events()
	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				return "", errors.New("conversation ended before answer completed")
			}
			if debug {
				slog.Info("event", "kind", event.Kind, "text", event.Text, "pending_work", event.PendingWork, "frame", event.Frame)
			}
			switch event.Kind {
			case "response_delta":
				answer.WriteString(event.Text)
			case "error":
				return "", fmt.Errorf("agent error: %s", event.Error)
			case "responded":
				if !event.PendingWork {
					if event.Text != "" {
						return normalizeReply(event.Text), nil
					}
					return normalizeReply(answer.String()), nil
				}
			}
		}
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
			cutoff := time.Now().Add(-sessionIdleTTL)
			var expired []*managedSession
			s.sessionsMu.Lock()
			for id, ms := range s.sessions {
				if ms.mu.TryLock() {
					if ms.lastUsed.Before(cutoff) {
						delete(s.sessions, id)
						expired = append(expired, ms)
					}
					ms.mu.Unlock()
				}
			}
			s.sessionsMu.Unlock()

			for _, ms := range expired {
				ms.mu.Lock()
				if ms.session != nil {
					closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					_ = ms.session.Close(closeCtx)
					cancel()
					ms.session = nil
				}
				ms.mu.Unlock()
			}
		}
	}
}

func (s *server) closeAllSessions(ctx context.Context) {
	s.sessionsMu.Lock()
	all := make([]*managedSession, 0, len(s.sessions))
	for id, ms := range s.sessions {
		all = append(all, ms)
		delete(s.sessions, id)
	}
	s.sessionsMu.Unlock()

	for _, ms := range all {
		ms.mu.Lock()
		if ms.session != nil {
			_ = ms.session.Close(ctx)
			ms.session = nil
		}
		ms.mu.Unlock()
	}
}

func corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func getenvDefault(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func findProjectRoot() string {
	wd, err := os.Getwd()
	if err != nil {
		return "."
	}
	dir := wd
	for range 4 {
		if _, err := os.Stat(filepath.Join(dir, "agents", agentName, "agent.yaml")); err == nil {
			return dir
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			break
		}
		dir = parent
	}
	return wd
}

func loadDotEnv(path string) {
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		key, val, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		key = strings.TrimSpace(key)
		val = strings.Trim(strings.TrimSpace(val), `"'`)
		if key != "" && os.Getenv(key) == "" {
			_ = os.Setenv(key, val)
		}
	}
}
