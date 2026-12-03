// Command backend serves the Kitebase support agent over HTTP.
//
// The agent itself (instructions, knowledge, skills) lives in agents/kitebase-support and
// runs in Stream's agents backend. This process syncs that folder, opens one session per
// /chat request and runs the agent's one function, get_order_status, against the orders API.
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
	"regexp"
	"slices"
	"strings"
	"sync/atomic"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
	"github.com/google/uuid"
)

const agentName = "kitebase-support"

var (
	ordersAPI  = strings.TrimRight(envOr("ORDERS_API_URL", "http://127.0.0.1:8090"), "/")
	agentDir   = envOr("AGENT_DIR", "agents/"+agentName)
	httpClient = &http.Client{Timeout: 15 * time.Second}
	ready      atomic.Bool
)

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

// GetOrderStatus is the agent's one tool.
type GetOrderStatus struct {
	OrderID string `json:"order_id" schema:"the order number exactly as the customer gave it, e.g. ORD-1001"`
}

func (GetOrderStatus) Name() string { return "get_order_status" }
func (GetOrderStatus) Description() string {
	return "Look up one store order (Scribe tablet and accessories) by its order number: status, items, carrier, tracking number, ETA and detail. Only for questions about a specific order."
}

func (g GetOrderStatus) Run(ctx context.Context) (any, error) {
	id := normalizeOrderID(g.OrderID)
	log.Printf("get_order_status(%q) -> %q", g.OrderID, id)
	if id == "" {
		return map[string]string{"error": "order_id is required"}, nil
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, ordersAPI+"/orders/"+url.PathEscape(id), nil)
	if err != nil {
		return nil, errors.New("could not look up the order")
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		log.Printf("orders api: %v", err)
		return nil, errors.New("the order system is unavailable right now")
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	if resp.StatusCode == http.StatusNotFound {
		return map[string]string{"error": "order_not_found", "order_id": id}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("the order system answered %d", resp.StatusCode)
	}
	var order map[string]any
	if err := json.Unmarshal(body, &order); err != nil {
		return nil, errors.New("the order system sent an unreadable answer")
	}
	for _, private := range []string{"customer_email", "customer_name", "email", "name", "shipping_address", "address", "phone"} {
		delete(order, private)
	}
	return order, nil
}

var (
	orderIDDigits = regexp.MustCompile(`^#?\s*(\d+)$`)
	orderIDLoose  = regexp.MustCompile(`^ORD[\s_#:.-]*(\d+)$`)
)

// normalizeOrderID turns what a customer typed ("ord 1004", "#1004", "1004") into ORD-1004.
func normalizeOrderID(raw string) string {
	id := strings.ToUpper(strings.TrimSpace(raw))
	id = strings.Trim(id, ".,;:!?\"'`()[]")
	if m := orderIDLoose.FindStringSubmatch(id); m != nil {
		return "ORD-" + m[1]
	}
	if m := orderIDDigits.FindStringSubmatch(id); m != nil {
		return "ORD-" + m[1]
	}
	return id
}

var orderMentions = []*regexp.Regexp{
	regexp.MustCompile(`(?i)\bORD[\s_#:-]*(\d{3,})\b`),
	regexp.MustCompile(`(?i)\border\s*(?:number|num|no\.?|id)?\s*[#:]?\s*(\d{3,})\b`),
}

// withOrderNumbers names the order numbers a message mentions, in their canonical ORD-<digits>
// form. The router only lets the model look up an order whose number the customer gave as an
// order's, and customers often write just "ORD 1004" or "order 1004".
func withOrderNumbers(message string) string {
	var ids []string
	for _, pattern := range orderMentions {
		for _, m := range pattern.FindAllStringSubmatch(message, -1) {
			id := "ORD-" + m[1]
			if !slices.Contains(ids, id) {
				ids = append(ids, id)
			}
		}
	}
	if len(ids) == 0 {
		return message
	}
	word := regexp.MustCompile(`(?i)\border`).MatchString(message)
	missing := false
	for _, id := range ids {
		if !strings.Contains(message, id) {
			missing = true
		}
	}
	if word && !missing {
		return message
	}
	label := "Order number"
	if len(ids) > 1 {
		label = "Order numbers"
	}
	return fmt.Sprintf("%s\n\n(%s: %s)", message, label, strings.Join(ids, ", "))
}

// regions are the hosted router's regions to open sessions in, tried in turn. An empty name
// is the router's nearest healthy region.
var regions = strings.Split(envOr("STREAM_ACCELERATION_REGIONS", "us-east4,us-west1,europe-west4"), ",")

func newAgent(region string) (*agents.Agent, error) {
	return agents.New(agents.Options{
		Name:  agentName,
		Dir:   agentDir,
		Tools: []tools.Tool{GetOrderStatus{}},
		LLM: stream.Accelerated(stream.Config{
			Agent:   agentName,
			Backend: stream.Backend{Region: strings.TrimSpace(region)},
		}),
	})
}

func ask(ctx context.Context, region, message string) (string, error) {
	agent, err := newAgent(region)
	if err != nil {
		return "", err
	}
	session, err := agent.Chat(ctx, agents.SessionOptions{
		AgentID: "web-" + uuid.NewString(),
		Title:   truncate(message, 80),
	})
	if err != nil {
		return "", fmt.Errorf("opening a session: %w", err)
	}
	defer func() {
		closeCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = session.Close(closeCtx)
	}()

	events := session.Events()
	if _, err := session.Responses.Create(ctx, withOrderNumbers(message)); err != nil {
		return "", fmt.Errorf("asking: %w", err)
	}
	// Deltas can arrive out of order; a responded event carries the whole text of its reply.
	var replies []string
	answer := func() (string, error) {
		text := strings.TrimSpace(strings.Join(replies, "\n\n"))
		if text == "" {
			return "", errors.New("the agent sent no reply")
		}
		return text, nil
	}
	for {
		select {
		case <-ctx.Done():
			if len(replies) > 0 {
				return answer()
			}
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				return answer()
			}
			if os.Getenv("DEBUG_EVENTS") != "" && event.Kind != "response_delta" {
				frame, _ := json.Marshal(event.Frame)
				log.Printf("event %s %s", event.Kind, truncate(string(frame), 600))
			}
			switch event.Kind {
			case "responded":
				if text := strings.TrimSpace(event.Text); text != "" {
					replies = append(replies, text)
				}
				if !event.PendingWork && len(replies) > 0 {
					return answer()
				}
			case "error":
				log.Printf("session error: %s", event.Error)
			}
		}
	}
}

// askHedged asks in a fresh session, and starts another one whenever the latest has failed
// or has not answered within hedgeAfter, so one stuck session does not sink the request.
func askHedged(parent context.Context, message string) (string, error) {
	const (
		maxAttempts = 6
		hedgeAfter  = 15 * time.Second
	)
	ctx, cancel := context.WithTimeout(parent, 110*time.Second)
	defer cancel()

	type result struct {
		reply string
		err   error
	}
	results := make(chan result, maxAttempts)
	attempt := 0
	launch := func() {
		region := regions[attempt%len(regions)]
		attempt++
		go func() {
			reply, err := ask(ctx, region, message)
			if err != nil {
				err = fmt.Errorf("region %q: %w", region, err)
			}
			results <- result{reply, err}
		}()
	}

	launch()
	started, running := 1, 1
	timer := time.NewTimer(hedgeAfter)
	defer timer.Stop()
	var lastErr error
	for {
		select {
		case res := <-results:
			running--
			if res.err == nil {
				return res.reply, nil
			}
			lastErr = res.err
			log.Printf("chat attempt failed: %v", res.err)
			if ctx.Err() != nil || started >= maxAttempts {
				if running == 0 {
					return "", lastErr
				}
				continue
			}
			launch()
			started++
			running++
			timer.Reset(hedgeAfter)
		case <-timer.C:
			if started < maxAttempts {
				log.Printf("no answer after %s, starting another session", hedgeAfter)
				launch()
				started++
				running++
				timer.Reset(hedgeAfter)
			}
		case <-ctx.Done():
			if lastErr == nil {
				lastErr = ctx.Err()
			}
			return "", lastErr
		}
	}
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	port := envOr("PORT", "8080")

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if !ready.Load() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Message string `json:"message"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil || strings.TrimSpace(in.Message) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
			return
		}
		started := time.Now()
		reply, err := askHedged(r.Context(), in.Message)
		log.Printf("chat %q -> %q (%s, err=%v)", in.Message, reply, time.Since(started).Round(time.Millisecond), err)
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"reply": reply})
	})

	go func() {
		for {
			agent, err := newAgent(regions[0])
			if err == nil {
				ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
				_, err = agent.Sync(ctx)
				cancel()
			}
			if err == nil {
				log.Printf("agent %s synced", agentName)
				ready.Store(true)
				return
			}
			log.Printf("syncing the agent: %v; retrying", err)
			time.Sleep(3 * time.Second)
		}
	}()

	log.Printf("backend listening on :%s, orders API %s", port, ordersAPI)
	log.Fatal(http.ListenAndServe(":"+port, cors(mux)))
}
