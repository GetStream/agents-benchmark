// Command backend serves the Kitebase support agent over HTTP.
//
// The agent itself (instructions, knowledge, skills, model) lives in agents/kitebase-support-stream3
// and runs on Stream Agents. Each POST /chat opens a new Stream Agents text session, offers it
// the get_order_status function, which runs here against the orders API, and returns the
// agent's whole reply.
package main

import (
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
	"slices"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/acceleration"
	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const agentName = "kitebase-support-stream3"

var (
	ordersAPIURL string
	agentDir     string
	httpClient   = &http.Client{Timeout: 15 * time.Second}
	logger       = slog.New(slog.NewTextHandler(os.Stderr, nil))
)

// GetOrderStatus is the one function the agent may call.
type GetOrderStatus struct {
	OrderID string `json:"order_id" schema:"the store order number exactly as the customer gave it, e.g. ORD-1001"`
}

func (GetOrderStatus) Name() string { return "get_order_status" }
func (GetOrderStatus) Description() string {
	return "Look up one Kitebase store order by its order number (like ORD-1001): status, items, carrier, tracking number, ETA and status detail. Use only when the customer asks about a specific order."
}

func (g GetOrderStatus) Run(ctx context.Context) (any, error) {
	id := normalizeOrderID(g.OrderID)
	if id == "" {
		return map[string]string{"error": "order_id is required"}, nil
	}
	endpoint := strings.TrimRight(ordersAPIURL, "/") + "/orders/" + url.PathEscape(id)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("orders API unreachable: %w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	logger.Info("get_order_status", "order_id", id, "status", resp.StatusCode)
	var order map[string]any
	if err := json.Unmarshal(body, &order); err != nil {
		return nil, fmt.Errorf("orders API answered %d", resp.StatusCode)
	}
	if resp.StatusCode == http.StatusNotFound {
		return map[string]string{"error": "order_not_found", "order_id": id}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("orders API answered %d", resp.StatusCode)
	}
	// The agent must never reveal personal details on an order.
	delete(order, "customer_email")
	delete(order, "customer_name")
	delete(order, "shipping_address")
	return order, nil
}

// regions are tried in turn across retries; "" is Stream's nearest healthy region.
var regions []string

var orderNumber = regexp.MustCompile(`^(?i:ORD)?[\s#_-]*(\d+)$`)

// normalizeOrderID turns what a customer typed, such as "ord 1003", "#1003" or "1003", into
// the store's form, ORD-1003. Anything else is passed through trimmed.
func normalizeOrderID(raw string) string {
	id := strings.TrimSpace(raw)
	if m := orderNumber.FindStringSubmatch(id); m != nil {
		return "ORD-" + m[1]
	}
	return id
}

var orderMentions = []*regexp.Regexp{
	regexp.MustCompile(`(?i)\bORD[\s#_-]*(\d{3,})\b`),
	regexp.MustCompile(`(?i)\border\s*(?:number|num|no\.?)?\s*[:#]?\s*#?\s*(\d{3,})\b`),
}

// withOrderNumbers appends the order numbers a message names, in the store's form. The
// router refuses an order_id the customer did not say as an order ("Where is ORD-1005?"
// names no order), and a customer may write "order 1005" for ORD-1005.
func withOrderNumbers(message string) string {
	var found []string
	for _, pattern := range orderMentions {
		for _, m := range pattern.FindAllStringSubmatch(message, -1) {
			if id := "ORD-" + m[1]; !slices.Contains(found, id) {
				found = append(found, id)
			}
		}
	}
	if len(found) == 0 {
		return message
	}
	label := "Order number mentioned"
	if len(found) > 1 {
		label = "Order numbers mentioned"
	}
	return fmt.Sprintf("%s\n\n(%s: %s)", message, label, strings.Join(found, ", "))
}

func newAgent(region string) (*agents.Agent, error) {
	return agents.New(agents.Options{
		Name: agentName,
		Dir:  agentDir,
		LLM:  stream.Accelerated(stream.Config{Agent: agentName, Backend: stream.Backend{Region: region}}),
		// Declared on each session rather than as an app tool hosted by a dispatch worker:
		// the Stream app is shared, and an app tool's calls go to whichever worker hosts it.
		Tools:  []tools.Tool{GetOrderStatus{}},
		Logger: logger,
	})
}

var sessionCounter atomic.Uint64

// ask holds one whole conversation: a new session, one question, the full reply.
func ask(ctx context.Context, region, message string) (string, error) {
	agent, err := newAgent(region)
	if err != nil {
		return "", err
	}
	agentID := fmt.Sprintf("kitebase-web-%d-%d", time.Now().UnixNano(), sessionCounter.Add(1))
	openCtx, cancelOpen := context.WithTimeout(ctx, 25*time.Second)
	session, err := agent.Sessions.Create(openCtx, agents.SessionOptions{
		AgentID: agentID,
		Title:   message,
	})
	cancelOpen()
	if err != nil {
		return "", fmt.Errorf("opening session: %w", err)
	}
	defer func() {
		closing, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
		defer cancel()
		session.Close(closing)
	}()

	askCtx, cancelAsk := context.WithTimeout(ctx, 30*time.Second)
	response, err := session.Responses.Create(askCtx, withOrderNumbers(message))
	cancelAsk()
	if err != nil {
		return "", fmt.Errorf("asking: %w", err)
	}

	// Deltas are only a fallback: the turn's recorded answer items are the reply as written.
	var streamed, current strings.Builder
	events := session.Events()
	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				if s := strings.TrimSpace(streamed.String() + current.String()); s != "" {
					return recordedAnswer(ctx, response, s), nil
				}
				return "", errors.New("session ended without a reply")
			}
			switch event.Kind {
			case "response_delta":
				current.WriteString(event.Text)
			case "responded":
				if t := strings.TrimSpace(current.String()); t != "" {
					if streamed.Len() > 0 {
						streamed.WriteString("\n\n")
					}
					streamed.WriteString(t)
				}
				current.Reset()
				if !event.PendingWork {
					return recordedAnswer(ctx, response, strings.TrimSpace(streamed.String())), nil
				}
			case "error":
				logger.Warn("session error", "error", event.Error)
			}
		}
	}
}

// recordedAnswer reads what the agent answered in this turn, as the backend recorded it.
func recordedAnswer(ctx context.Context, response *client.AgentResponse, streamed string) string {
	for attempt := 0; attempt < 4; attempt++ {
		if attempt > 0 {
			time.Sleep(time.Duration(attempt) * 400 * time.Millisecond)
		}
		readCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		items, err := response.Items.All(readCtx)
		cancel()
		if err != nil {
			logger.Warn("reading the turn's items", "error", err)
			continue
		}
		var parts []string
		for _, item := range items {
			if item.Kind == acceleration.AgentResponseItemKindToolResult && item.Text != nil {
				logger.Info("tool result", "tool", deref(item.ToolName), "result", *item.Text)
			}
			if item.Kind == acceleration.AgentResponseItemKindAnswer && item.Text != nil {
				if t := strings.TrimSpace(*item.Text); t != "" {
					parts = append(parts, t)
				}
			}
		}
		if len(parts) > 0 {
			return strings.Join(parts, "\n\n")
		}
	}
	return streamed
}

func cors(next http.Handler) http.Handler {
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

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func envOr(key, fallback string) string {
	if v, ok := os.LookupEnv(key); ok {
		return v
	}
	return fallback
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	ordersAPIURL = os.Getenv("ORDERS_API_URL")
	if ordersAPIURL == "" {
		ordersAPIURL = "http://127.0.0.1:8090"
	}
	agentDir = os.Getenv("AGENT_DIR")
	if agentDir == "" {
		exe, _ := os.Executable()
		agentDir = filepath.Join(filepath.Dir(exe), "..", "agents", agentName)
		if _, err := os.Stat(filepath.Join(agentDir, "agent.yaml")); err != nil {
			agentDir = filepath.Join("agents", agentName)
		}
	}

	// STREAM_ACCELERATION_REGIONS is a comma-separated list, such as "us-east4,us-west1,".
	for _, r := range strings.Split(envOr("STREAM_ACCELERATION_REGIONS", "us-east4,us-east4,us-west1,"), ",") {
		regions = append(regions, strings.TrimSpace(r))
	}
	os.Unsetenv("STREAM_ACCELERATION_REGION")

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	var ready atomic.Bool
	go func() {
		for attempt := 1; ctx.Err() == nil; attempt++ {
			agent, err := newAgent(regions[(attempt-1)%len(regions)])
			if err == nil {
				syncCtx, cancel := context.WithTimeout(ctx, 5*time.Minute)
				_, err = agent.Sync(syncCtx)
				cancel()
			}
			if err == nil {
				logger.Info("agent synced", "dir", agentDir)
				ready.Store(true)
				return
			}
			logger.Error("syncing agent", "attempt", attempt, "error", err)
			if attempt >= 3 {
				// The stored config is still usable; serve it rather than never coming up.
				ready.Store(true)
				return
			}
			time.Sleep(3 * time.Second)
		}
	}()

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if !ready.Load() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Message string `json:"message"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil || strings.TrimSpace(req.Message) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
			return
		}
		var reply string
		var err error
		for attempt := 1; attempt <= 4; attempt++ {
			askCtx, cancel := context.WithTimeout(r.Context(), 75*time.Second)
			region := regions[(attempt-1)%len(regions)]
			reply, err = ask(askCtx, region, req.Message)
			cancel()
			if err == nil && reply != "" {
				break
			}
			if err == nil {
				err = errors.New("empty reply")
			}
			logger.Warn("chat attempt failed", "attempt", attempt, "region", region, "error", err)
			if r.Context().Err() != nil {
				break
			}
		}
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": err.Error()})
			return
		}
		logger.Info("chat", "message", req.Message, "reply", reply)
		writeJSON(w, http.StatusOK, map[string]string{"reply": reply})
	})

	server := &http.Server{Addr: ":" + port, Handler: cors(mux)}
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdown)
	}()
	logger.Info("backend listening", "port", port, "orders_api", ordersAPIURL)
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("server", "error", err)
		os.Exit(1)
	}
}
