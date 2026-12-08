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
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const (
	agentName        = "kitebase-support"
	sessionIdleTTL   = 15 * time.Minute
	chatTurnTimeout  = 120 * time.Second
	orderHTTPTimeout = 10 * time.Second
)

type GetOrderStatusInput struct {
	OrderNumber string `json:"order_number" schema:"The store order number to look up, e.g. ORD-1001"`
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

type managedSession struct {
	mu       sync.Mutex
	session  *client.Session
	lastUsed time.Time
}

type server struct {
	api          *client.Client
	agent        *client.Agent
	tools        *tools.Registry
	ordersAPIURL string
	httpClient   *http.Client

	sessionsMu sync.Mutex
	sessions   map[string]*managedSession
}

func main() {
	log.SetFlags(log.LstdFlags | log.Lmicroseconds)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	ordersAPIURL := strings.TrimRight(strings.TrimSpace(os.Getenv("ORDERS_API_URL")), "/")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}

	agentDir, err := findAgentDir()
	if err != nil {
		log.Fatalf("locate agent directory: %v", err)
	}

	log.Printf("loading Stream agent from %s", agentDir)
	ag, err := agents.New(agents.Options{
		Name: agentName,
		Dir:  agentDir,
	})
	if err != nil {
		log.Fatalf("initialize agent: %v", err)
	}

	syncCtx, cancelSync := context.WithTimeout(ctx, 90*time.Second)
	cfg, err := ag.Sync(syncCtx)
	cancelSync()
	if err != nil {
		log.Fatalf("sync agent to Stream: %v", err)
	}
	log.Printf("synced Stream agent %q (id=%s)", cfg.Name, cfg.Id)

	api, err := client.New(stream.Backend{})
	if err != nil {
		log.Fatalf("initialize Stream client: %v", err)
	}

	srv := &server{
		api:          api,
		agent:        api.Agent(agentName),
		tools:        tools.NewRegistry(),
		ordersAPIURL: ordersAPIURL,
		httpClient:   &http.Client{Timeout: orderHTTPTimeout},
		sessions:     make(map[string]*managedSession),
	}

	err = tools.Register(
		srv.tools,
		"get_order_status",
		"Look up the live record (status, items, carrier, tracking number, estimated delivery date, and status_detail) for a specific Kitebase store order by order_number (for example ORD-1001). Always call this whenever the user mentions a specific order number (including checking status, tracking, items, delays, customs, missing packages, cancellation eligibility, changing shipping address, returns, warranty, or hardware refund status). Do not call when no specific order number is mentioned.",
		srv.getOrderStatus,
		tools.DisplayTitle("Checking order status"),
	)
	if err != nil {
		log.Fatalf("register get_order_status tool: %v", err)
	}

	go srv.reapIdleSessions(ctx)

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		log.Printf("kitebase-support backend listening on :%s (orders_api=%s)", port, ordersAPIURL)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case <-ctx.Done():
		log.Printf("shutting down backend...")
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = httpServer.Shutdown(shutdownCtx)
		srv.closeAllSessions()
	case err := <-errCh:
		if err != nil {
			log.Fatalf("http server error: %v", err)
		}
	}
}

func findAgentDir() (string, error) {
	if envDir := strings.TrimSpace(os.Getenv("AGENT_DIR")); envDir != "" {
		if _, err := os.Stat(filepath.Join(envDir, agents.AgentFile)); err == nil {
			return envDir, nil
		}
		return "", fmt.Errorf("AGENT_DIR %q does not contain %s", envDir, agents.AgentFile)
	}
	candidates := []string{
		filepath.Join("agents", agentName),
		filepath.Join("..", "agents", agentName),
	}
	if exe, err := os.Executable(); err == nil {
		exeDir := filepath.Dir(exe)
		candidates = append(candidates,
			filepath.Join(exeDir, "agents", agentName),
			filepath.Join(exeDir, "..", "agents", agentName),
		)
	}
	for _, dir := range candidates {
		if _, err := os.Stat(filepath.Join(dir, agents.AgentFile)); err == nil {
			abs, err := filepath.Abs(dir)
			if err != nil {
				return dir, nil
			}
			return abs, nil
		}
	}
	return "", fmt.Errorf("could not find agents/%s/%s", agentName, agents.AgentFile)
}

func (s *server) getOrderStatus(ctx context.Context, in GetOrderStatusInput) (any, error) {
	orderID := strings.TrimPrefix(strings.TrimSpace(in.OrderNumber), "#")
	if orderID == "" {
		return map[string]any{"error": "missing_order_id"}, nil
	}

	endpoint := s.ordersAPIURL + "/orders/" + url.PathEscape(orderID)
	log.Printf("tool get_order_status order_id=%q -> GET %s", orderID, endpoint)

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, fmt.Errorf("build order request: %w", err)
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("call orders API: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, fmt.Errorf("read orders API response: %w", err)
	}

	if resp.StatusCode == http.StatusNotFound {
		return map[string]any{"error": "order_not_found", "order_id": orderID}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("orders API returned status %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
	}

	var record map[string]any
	if err := json.Unmarshal(body, &record); err != nil {
		return nil, fmt.Errorf("decode orders API JSON: %w", err)
	}

	// Enforce privacy policy from knowledge/order-tracking.md: never expose
	// personal email, name, or shipping address from order records.
	delete(record, "customer_email")
	delete(record, "email")
	delete(record, "customer_name")
	delete(record, "name")
	delete(record, "shipping_address")
	delete(record, "address")

	return record, nil
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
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

	ctx, cancel := context.WithTimeout(r.Context(), chatTurnTimeout)
	defer cancel()

	var (
		reply string
		err   error
	)
	convID := strings.TrimSpace(req.ConversationID)
	if convID == "" {
		reply, err = s.askOneShot(ctx, msg)
	} else {
		reply, err = s.askConversation(ctx, convID, msg)
	}
	if err != nil {
		log.Printf("chat error (conv=%q): %v", convID, err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to generate support reply"})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) createSession(ctx context.Context) (*client.Session, error) {
	return s.agent.Sessions.Create(ctx, client.SessionOptions{
		Incognito: true,
		Tools:     s.tools,
	})
}

func (s *server) askOneShot(ctx context.Context, message string) (string, error) {
	session, err := s.createSession(ctx)
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()

	return askSession(ctx, session, message)
}

func (s *server) askConversation(ctx context.Context, convID, message string) (string, error) {
	s.sessionsMu.Lock()
	ms, ok := s.sessions[convID]
	if !ok {
		ms = &managedSession{lastUsed: time.Now()}
		s.sessions[convID] = ms
	}
	s.sessionsMu.Unlock()

	ms.mu.Lock()
	defer ms.mu.Unlock()
	ms.lastUsed = time.Now()

	if ms.session == nil {
		sess, err := s.createSession(ctx)
		if err != nil {
			return "", fmt.Errorf("create conversation session: %w", err)
		}
		ms.session = sess
	}

	reply, err := askSession(ctx, ms.session, message)
	if err != nil {
		// If the cached session dropped, retry once with a fresh session.
		closeCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		_ = ms.session.Close(closeCtx)
		cancel()
		ms.session = nil

		sess, createErr := s.createSession(ctx)
		if createErr != nil {
			return "", err
		}
		ms.session = sess
		reply, err = askSession(ctx, ms.session, message)
		if err != nil {
			closeCtx2, cancel2 := context.WithTimeout(context.Background(), 5*time.Second)
			_ = ms.session.Close(closeCtx2)
			cancel2()
			ms.session = nil
			return "", err
		}
	}
	ms.lastUsed = time.Now()
	return reply, nil
}

var numericEnDashRe = regexp.MustCompile(`(\d)[\x{2012}\x{2013}\x{2014}](\d)`)

func normalizeReply(s string) string {
	s = strings.TrimSpace(s)
	return numericEnDashRe.ReplaceAllString(s, "${1}-${2}")
}

func askSession(ctx context.Context, session *client.Session, message string) (string, error) {
	if _, err := session.Responses.Create(ctx, message); err != nil {
		return "", fmt.Errorf("send response request: %w", err)
	}

	var answer strings.Builder
	events := session.Events()
	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				if answer.Len() > 0 {
					return normalizeReply(answer.String()), nil
				}
				return "", errors.New("session event stream closed before response completed")
			}
			switch event.Kind {
			case "response_delta":
				answer.WriteString(event.Text)
			case "error":
				return "", fmt.Errorf("stream agent error: %s", event.Error)
			case "responded":
				if !event.PendingWork {
					out := strings.TrimSpace(event.Text)
					if out == "" {
						out = strings.TrimSpace(answer.String())
					}
					return normalizeReply(out), nil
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
					} else {
						ms.mu.Unlock()
					}
				}
			}
			s.sessionsMu.Unlock()

			for _, ms := range expired {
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

func (s *server) closeAllSessions() {
	s.sessionsMu.Lock()
	all := make([]*managedSession, 0, len(s.sessions))
	for id, ms := range s.sessions {
		delete(s.sessions, id)
		all = append(all, ms)
	}
	s.sessionsMu.Unlock()

	for _, ms := range all {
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
