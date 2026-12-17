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
	OrderID string `json:"order_id" schema:"The Kitebase store order ID, for example ORD-1001"`
}

type chatRequest struct {
	Message        string `json:"message"`
	ConversationID string `json:"conversation_id,omitempty"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type errorResponse struct {
	Error string `json:"error"`
}

type conversationEntry struct {
	mu      sync.Mutex
	session *client.Session
	lastUse time.Time
}

type server struct {
	api          *client.Client
	toolRegistry *tools.Registry
	logger       *slog.Logger

	mu            sync.Mutex
	conversations map[string]*conversationEntry
}

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	loadDotEnv(".env", "../.env")

	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}
	agentDir := findAgentDir()
	logger.Info("starting kitebase-support backend",
		"port", port,
		"orders_api_url", ordersAPIURL,
		"agent_dir", agentDir,
	)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// Build tool registry for session-local execution of get_order_status.
	httpClient := &http.Client{Timeout: 15 * time.Second}
	toolRegistry := tools.NewRegistry()
	err := tools.Register(
		toolRegistry,
		"get_order_status",
		"Look up the live status of a specific Kitebase store order by order_id (e.g. ORD-1001). Only call this when the customer asks about a specific order.",
		makeGetOrderStatusTool(httpClient, ordersAPIURL, logger),
		tools.DisplayTitle("Looking up order status"),
	)
	if err != nil {
		logger.Error("failed to register get_order_status tool", "error", err)
		os.Exit(1)
	}

	// Sync agent folder (agent.yaml, instructions.md, skills/, knowledge/) to Stream Agents.
	syncCtx, syncCancel := context.WithTimeout(ctx, 2*time.Minute)
	agent, err := agents.New(agents.Options{
		Name:   agentName,
		Dir:    agentDir,
		Logger: logger,
	})
	if err != nil {
		syncCancel()
		logger.Error("failed to load agent folder", "error", err)
		os.Exit(1)
	}
	cfg, err := agent.Sync(syncCtx)
	syncCancel()
	if err != nil {
		logger.Error("failed to sync agent with Stream Agents", "error", err)
		os.Exit(1)
	}
	logger.Info("agent synced with Stream Agents", "id", cfg.Id, "name", cfg.Name)

	api, err := client.New(stream.Backend{})
	if err != nil {
		logger.Error("failed to create Stream Agents client", "error", err)
		os.Exit(1)
	}

	srv := &server{
		api:           api,
		toolRegistry:  toolRegistry,
		logger:        logger,
		conversations: make(map[string]*conversationEntry),
	}

	// Periodically clean up idle multi-turn sessions.
	go srv.reapIdleSessions(ctx)

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		srv.closeAllSessions(shutdownCtx)
		_ = httpServer.Shutdown(shutdownCtx)
	}()

	logger.Info("listening", "addr", httpServer.Addr)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("http server failed", "error", err)
		os.Exit(1)
	}
}

func makeGetOrderStatusTool(httpClient *http.Client, ordersAPIURL string, logger *slog.Logger) func(context.Context, GetOrderStatusInput) (any, error) {
	return func(ctx context.Context, in GetOrderStatusInput) (any, error) {
		orderID := strings.TrimSpace(in.OrderID)
		if orderID == "" {
			return map[string]any{
				"found": false,
				"error": "order_id is required",
			}, nil
		}

		endpoint := fmt.Sprintf("%s/orders/%s", ordersAPIURL, url.PathEscape(orderID))
		logger.Info("calling orders API", "order_id", orderID, "url", endpoint)

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return nil, fmt.Errorf("failed to create order lookup request")
		}
		resp, err := httpClient.Do(req)
		if err != nil {
			logger.Error("orders API request failed", "order_id", orderID, "error", err)
			return nil, fmt.Errorf("orders service is currently unavailable")
		}
		defer resp.Body.Close()

		body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		if err != nil {
			return nil, fmt.Errorf("failed to read order lookup response")
		}

		if resp.StatusCode == http.StatusNotFound {
			return map[string]any{
				"found":    false,
				"order_id": orderID,
				"error":    "order_not_found",
			}, nil
		}
		if resp.StatusCode != http.StatusOK {
			logger.Error("orders API unexpected status", "order_id", orderID, "status", resp.StatusCode)
			return nil, fmt.Errorf("order lookup returned status %d", resp.StatusCode)
		}

		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, fmt.Errorf("failed to parse order details")
		}

		// Privacy policy: never expose customer email, name, or shipping address to the model or user.
		delete(order, "customer_email")
		delete(order, "email")
		delete(order, "customer_name")
		delete(order, "name")
		delete(order, "shipping_address")
		delete(order, "address")

		order["found"] = true
		return order, nil
	}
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
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	turnCtx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
	defer cancel()

	var (
		reply string
		err   error
	)
	if strings.TrimSpace(req.ConversationID) == "" {
		reply, err = s.askOneShot(turnCtx, msg)
	} else {
		reply, err = s.askConversation(turnCtx, strings.TrimSpace(req.ConversationID), msg)
	}
	if err != nil {
		s.logger.Error("chat turn failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to generate reply"})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) createSessionOnce(ctx context.Context) (*client.Session, error) {
	createCtx, cancel := context.WithTimeout(ctx, 3500*time.Millisecond)
	defer cancel()
	return s.api.Agent(agentName).Sessions.Create(createCtx, client.SessionOptions{
		Tools:  s.toolRegistry,
		Logger: s.logger,
	})
}

func (s *server) createSession(ctx context.Context) (*client.Session, error) {
	// Hedge session creation across Stream's cluster nodes: if the first attempt
	// hits a slow/unhealthy node (>2s), start a second attempt in parallel and
	// take whichever connects first.
	type result struct {
		sess *client.Session
		err  error
	}
	resCh := make(chan result, 2)
	hedgeCtx, cancelHedge := context.WithCancel(ctx)
	defer cancelHedge()

	startAttempt := func() {
		go func() {
			sess, err := s.createSessionOnce(hedgeCtx)
			resCh <- result{sess: sess, err: err}
		}()
	}

	startAttempt()
	timer := time.NewTimer(1200 * time.Millisecond)
	defer timer.Stop()

	launchedSecond := false
	var firstErr error
	pending := 1

	for pending > 0 {
		select {
		case <-ctx.Done():
			return nil, ctx.Err()
		case <-timer.C:
			if !launchedSecond {
				launchedSecond = true
				pending++
				startAttempt()
			}
		case res := <-resCh:
			pending--
			if res.err == nil && res.sess != nil {
				cancelHedge()
				// Drain any winner/loser from the second goroutine asynchronously so no session leaks.
				if pending > 0 {
					go func(rem int) {
						for range rem {
							extra := <-resCh
							if extra.sess != nil {
								closeCtx, c := context.WithTimeout(context.Background(), 3*time.Second)
								_ = extra.sess.Close(closeCtx)
								c()
							}
						}
					}(pending)
				}
				return res.sess, nil
			}
			firstErr = res.err
			if !launchedSecond && ctx.Err() == nil {
				launchedSecond = true
				pending++
				startAttempt()
			}
		}
	}
	if firstErr == nil {
		firstErr = errors.New("failed to create session")
	}
	return nil, firstErr
}

func (s *server) askOneShot(ctx context.Context, message string) (string, error) {
	var lastErr error
	const maxAttempts = 8
	for attempt := 1; attempt <= maxAttempts; attempt++ {
		session, err := s.createSession(ctx)
		if err != nil {
			lastErr = fmt.Errorf("creating session: %w", err)
			if attempt < maxAttempts && ctx.Err() == nil {
				s.logger.Warn("retrying session creation", "attempt", attempt, "error", err)
				time.Sleep(150 * time.Millisecond)
				continue
			}
			return "", lastErr
		}

		reply, retryable, err := s.runTurn(ctx, session, message)
		go func(sess *client.Session) {
			closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = sess.Close(closeCtx)
		}(session)

		if err == nil {
			return reply, nil
		}
		lastErr = err
		if attempt < maxAttempts && ctx.Err() == nil && (retryable || isTransientStreamError(err)) {
			s.logger.Warn("retrying transient chat turn error", "attempt", attempt, "error", err)
			time.Sleep(150 * time.Millisecond)
			continue
		}
		return "", lastErr
	}
	return "", lastErr
}

func isTransientStreamError(err error) bool {
	if err == nil {
		return false
	}
	msg := strings.ToLower(err.Error())
	return strings.Contains(msg, "could not be reached") ||
		strings.Contains(msg, "i/o timeout") ||
		strings.Contains(msg, "deadline exceeded") ||
		strings.Contains(msg, "502") ||
		strings.Contains(msg, "503") ||
		strings.Contains(msg, "504") ||
		strings.Contains(msg, "connection reset") ||
		strings.Contains(msg, "eof") ||
		strings.Contains(msg, "session ended before reply completed")
}

func (s *server) askConversation(ctx context.Context, conversationID, message string) (string, error) {
	s.mu.Lock()
	entry, ok := s.conversations[conversationID]
	if !ok {
		entry = &conversationEntry{lastUse: time.Now()}
		s.conversations[conversationID] = entry
	}
	s.mu.Unlock()

	entry.mu.Lock()
	defer entry.mu.Unlock()
	entry.lastUse = time.Now()

	var lastErr error
	const maxAttempts = 8
	for attempt := 1; attempt <= maxAttempts; attempt++ {
		if entry.session == nil {
			sess, err := s.createSession(ctx)
			if err != nil {
				lastErr = fmt.Errorf("creating conversation session: %w", err)
				if attempt < maxAttempts && ctx.Err() == nil {
					s.logger.Warn("retrying conversation session creation", "attempt", attempt, "error", err)
					time.Sleep(250 * time.Millisecond)
					continue
				}
				return "", lastErr
			}
			entry.session = sess
		}

		reply, retryable, err := s.runTurn(ctx, entry.session, message)
		if err == nil {
			return reply, nil
		}
		lastErr = err

		// Reset broken session and retry if transient.
		old := entry.session
		entry.session = nil
		go func(sess *client.Session) {
			closeCtx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			defer cancel()
			_ = sess.Close(closeCtx)
		}(old)

		if attempt < maxAttempts && ctx.Err() == nil && (retryable || isTransientStreamError(err)) {
			s.logger.Warn("retrying conversation turn after transient error", "attempt", attempt, "error", err)
			time.Sleep(250 * time.Millisecond)
			continue
		}
		return "", lastErr
	}
	return "", lastErr
}

func (s *server) runTurn(ctx context.Context, session *client.Session, message string) (string, bool, error) {
	// Responses.Create returns 202 immediately (<500ms) when the node is reachable.
	// If it stalls >4.5s, the session landed on an unreachable node; fail fast and retry.
	sendCtx, sendCancel := context.WithTimeout(ctx, 3500*time.Millisecond)
	turn, err := session.Responses.Create(sendCtx, message)
	sendCancel()
	if err != nil {
		// Responses.Create failed before the turn ran, so retrying on a fresh session is safe.
		return "", true, fmt.Errorf("sending message: %w", err)
	}

	var deltaAnswer strings.Builder
	var respondedParts []string
	events := session.Events()

	for {
		select {
		case <-ctx.Done():
			return "", false, ctx.Err()
		case event, ok := <-events:
			if !ok {
				if len(respondedParts) > 0 {
					return strings.TrimSpace(strings.Join(respondedParts, "\n\n")), false, nil
				}
				if deltaAnswer.Len() > 0 {
					return strings.TrimSpace(deltaAnswer.String()), false, nil
				}
				return "", true, errors.New("session ended before reply completed")
			}
			switch event.Kind {
			case "response_delta":
				deltaAnswer.WriteString(event.Text)
			case "error":
				return "", false, fmt.Errorf("agent error: %s", event.Error)
			case "responded":
				if trimmed := strings.TrimSpace(event.Text); trimmed != "" {
					respondedParts = append(respondedParts, trimmed)
				}
				if !event.PendingWork {
					// Prefer authoritative non-scrambled text from turn items or responded event.
					if turn != nil && turn.ID() != "" {
						itemsCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
						items, itemsErr := turn.Items.All(itemsCtx)
						cancel()
						if itemsErr == nil {
							var itemAnswers []string
							for _, item := range items {
								if item.Kind == "answer" && item.Text != nil {
									if t := strings.TrimSpace(*item.Text); t != "" {
										itemAnswers = append(itemAnswers, t)
									}
								}
							}
							if len(itemAnswers) > 0 {
								return strings.Join(itemAnswers, "\n\n"), false, nil
							}
						}
					}
					if len(respondedParts) > 0 {
						return strings.Join(respondedParts, "\n\n"), false, nil
					}
					return strings.TrimSpace(deltaAnswer.String()), false, nil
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
			cutoff := time.Now().Add(-15 * time.Minute)
			s.mu.Lock()
			for id, entry := range s.conversations {
				if entry.mu.TryLock() {
					if entry.lastUse.Before(cutoff) {
						if entry.session != nil {
							closeCtx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
							_ = entry.session.Close(closeCtx)
							cancel()
							entry.session = nil
						}
						delete(s.conversations, id)
					}
					entry.mu.Unlock()
				}
			}
			s.mu.Unlock()
		}
	}
}

func (s *server) closeAllSessions(ctx context.Context) {
	s.mu.Lock()
	entries := make([]*conversationEntry, 0, len(s.conversations))
	for _, entry := range s.conversations {
		entries = append(entries, entry)
	}
	s.conversations = make(map[string]*conversationEntry)
	s.mu.Unlock()

	for _, entry := range entries {
		entry.mu.Lock()
		if entry.session != nil {
			_ = entry.session.Close(ctx)
			entry.session = nil
		}
		entry.mu.Unlock()
	}
}

func withCORS(next http.Handler) http.Handler {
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

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func findAgentDir() string {
	candidates := []string{
		os.Getenv("AGENT_DIR"),
		filepath.Join("agents", agentName),
		filepath.Join("..", "agents", agentName),
	}
	for _, dir := range candidates {
		if dir == "" {
			continue
		}
		if _, err := os.Stat(filepath.Join(dir, "agent.yaml")); err == nil {
			return dir
		}
	}
	return filepath.Join("agents", agentName)
}

func loadDotEnv(paths ...string) {
	for _, path := range paths {
		f, err := os.Open(path)
		if err != nil {
			continue
		}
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
		_ = f.Close()
		return
	}
}
