// Command backend serves the Kitebase support agent over HTTP.
//
// The agent itself (instructions, knowledge, skills, model) lives in
// agents/kitebase-support-stream1 and runs in Stream's hosted router. This process opens one
// session per chat request and runs the get_order_status tool for it.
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
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/acceleration"
	"github.com/GetStream/Vision-Agents/sdks/go/client"
	"github.com/GetStream/Vision-Agents/sdks/go/stream"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const agentName = "kitebase-support-stream1"

var ordersAPI = strings.TrimRight(envOr("ORDERS_API_URL", "http://127.0.0.1:8090"), "/")

var maxAttempts = func() int {
	if n, err := strconv.Atoi(os.Getenv("CHAT_MAX_ATTEMPTS")); err == nil && n > 0 {
		return n
	}
	return 6
}()

var httpClient = &http.Client{Timeout: 15 * time.Second}

func envOr(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

type OrderLookup struct {
	OrderID string `json:"order_id" jsonschema:"description=the order number exactly as the customer gave it, e.g. ORD-1001"`
}

var orderNumber = regexp.MustCompile(`(?i)^#?\s*(?:ORD(?:ER)?)?[\s#:_-]*(\d+)$`)

// normalizeOrderID turns the ways customers write an order number (ord 1001, #1001, 1001)
// into the store's own form, ORD-1001.
func normalizeOrderID(raw string) string {
	id := strings.ToUpper(strings.TrimSpace(raw))
	if match := orderNumber.FindStringSubmatch(id); match != nil {
		return "ORD-" + match[1]
	}
	return id
}

func getOrderStatus(ctx context.Context, in OrderLookup) (any, error) {
	id := normalizeOrderID(in.OrderID)
	log.Printf("get_order_status(%q) -> %s", in.OrderID, id)
	if id == "" {
		return map[string]string{"error": "order_id_missing"}, nil
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, ordersAPI+"/orders/"+url.PathEscape(id), nil)
	if err != nil {
		return nil, errors.New("the order system could not be reached")
	}
	response, err := httpClient.Do(request)
	if err != nil {
		log.Printf("orders api: %v", err)
		return nil, errors.New("the order system could not be reached")
	}
	defer response.Body.Close()
	body, _ := io.ReadAll(response.Body)
	switch response.StatusCode {
	case http.StatusOK:
		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, errors.New("the order system answered with something unreadable")
		}
		delete(order, "customer_email")
		delete(order, "customer_name")
		delete(order, "shipping_address")
		return order, nil
	case http.StatusNotFound:
		return map[string]string{"error": "order_not_found", "order_id": id}, nil
	default:
		log.Printf("orders api: %s: %s", response.Status, body)
		return nil, errors.New("the order system is unavailable right now")
	}
}

// turn is one earlier message of the conversation, sent by a client that keeps its own thread.
type turn struct {
	Role string `json:"role"`
	Text string `json:"text"`
}

var mentionedOrder = []*regexp.Regexp{
	regexp.MustCompile(`(?i)\bORD[\s_#-]*(\d+)\b`),
	regexp.MustCompile(`(?i)\border\s*(?:number|num|no\.?|id)?\s*(?:is|was)?\s*[:#]?\s*(\d+)\b`),
	regexp.MustCompile(`#(\d{3,})\b`),
}

// mentionedOrders lists the order numbers the customer wrote, as written and in the store's form.
func mentionedOrders(texts ...string) []string {
	var found []string
	add := func(value string) {
		if value != "" && !slices.Contains(found, value) {
			found = append(found, value)
		}
	}
	for _, text := range texts {
		for _, pattern := range mentionedOrder {
			for _, match := range pattern.FindAllStringSubmatch(text, -1) {
				add("ORD-" + match[1])
				add(strings.TrimSpace(match[0]))
			}
		}
	}
	return found
}

type server struct {
	// One client per hosted router region; a failed attempt is retried on the next one.
	apis []*client.Client
	// instructions are the agent's own, from its folder. A session about an order is opened
	// with them plus the order numbers the customer gave: the router only lets the model pass
	// an order_id the customer named as an order, or one the operator's instructions hold.
	instructions string
}

func newTools() (*tools.Registry, error) {
	registry := tools.NewRegistry()
	err := tools.Register(registry, "get_order_status",
		"Look up the status, carrier, tracking number and estimated delivery of one specific Kitebase store order by its order number (like ORD-1001). Only for questions about a specific order.",
		getOrderStatus, tools.DisplayTitle("Looking up your order"))
	return registry, err
}

// ask opens a fresh session, asks one question and returns the agent's whole reply.
func (s *server) ask(ctx context.Context, api *client.Client, message string, history []turn) (string, error) {
	registry, err := newTools()
	if err != nil {
		return "", err
	}
	options := client.SessionOptions{Incognito: true, Tools: registry}
	userTexts := []string{message}
	for _, said := range history {
		if said.Role == "user" {
			userTexts = append(userTexts, said.Text)
		}
	}
	if orders := mentionedOrders(userTexts...); len(orders) > 0 && s.instructions != "" {
		options.Instructions = s.instructions + "\n\n## This conversation\n\nThe customer has given these order numbers in this conversation: " +
			strings.Join(orders, ", ") + ". Look them up with `get_order_status` when they ask about them.\n"
	}
	for _, said := range history {
		role := acceleration.HistoryRole(said.Role)
		if (role != "user" && role != "assistant") || strings.TrimSpace(said.Text) == "" {
			continue
		}
		options.History = append(options.History, acceleration.HistoryMessage{Role: role, Text: said.Text})
	}
	if len(options.History) > 100 {
		options.History = options.History[len(options.History)-100:]
	}
	opening, cancel := context.WithTimeout(ctx, 25*time.Second)
	defer cancel()
	session, err := api.Agent(agentName).Sessions.Create(opening, options)
	if err != nil {
		return "", fmt.Errorf("opening a session: %w", err)
	}
	defer session.Close(context.WithoutCancel(ctx))

	events := session.Events()
	if _, err := session.Responses.Create(opening, message); err != nil {
		return "", fmt.Errorf("asking: %w", err)
	}

	// The responded event carries the whole reply; the deltas are only a fallback.
	var reply, current strings.Builder
	for {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case event, ok := <-events:
			if !ok {
				if text := strings.TrimSpace(reply.String() + current.String()); text != "" {
					return text, nil
				}
				return "", errors.New("the session ended without an answer")
			}
			if os.Getenv("DEBUG_FRAMES") != "" {
				frame, _ := json.Marshal(event.Frame)
				log.Printf("frame %s", frame)
			}
			switch event.Kind {
			case "responding":
				current.Reset()
			case "response_delta":
				current.WriteString(event.Text)
			case "responded":
				part := strings.TrimSpace(event.Text)
				if part == "" {
					part = strings.TrimSpace(current.String())
				}
				current.Reset()
				if part != "" {
					if reply.Len() > 0 {
						reply.WriteString("\n\n")
					}
					reply.WriteString(part)
				}
				if !event.PendingWork {
					return strings.TrimSpace(reply.String()), nil
				}
			case "error":
				log.Printf("session %s error: %s", session.ID(), event.Error)
			}
		}
	}
}

func (s *server) chat(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	var body struct {
		Message string `json:"message"`
		History []turn `json:"history"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || strings.TrimSpace(body.Message) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
		return
	}

	log.Printf("chat: message=%q history=%d", body.Message, len(body.History))
	var reply string
	var err error
	for attempt := 0; attempt < maxAttempts; attempt++ {
		ctx, cancel := context.WithTimeout(r.Context(), 100*time.Second)
		reply, err = s.ask(ctx, s.apis[attempt%len(s.apis)], body.Message, body.History)
		cancel()
		if err == nil && reply != "" {
			break
		}
		log.Printf("chat attempt %d failed: reply=%q err=%v", attempt+1, reply, err)
		if r.Context().Err() != nil {
			break
		}
		time.Sleep(time.Second)
	}
	if err != nil || reply == "" {
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "the agent could not answer"})
		return
	}
	log.Printf("chat: reply=%q", reply)
	writeJSON(w, http.StatusOK, map[string]string{"reply": reply})
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func cors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		next.ServeHTTP(w, r)
	})
}

func main() {
	s := &server{}
	agentDir := envOr("AGENT_DIR", "agents/"+agentName)
	if instructions, err := os.ReadFile(filepath.Join(agentDir, "instructions.md")); err == nil {
		s.instructions = strings.TrimSpace(string(instructions))
	} else {
		log.Printf("no agent instructions at %s: %v", agentDir, err)
	}
	if os.Getenv(stream.URLEnv) != "" {
		api, err := client.New(stream.Backend{})
		if err != nil {
			log.Fatal(err)
		}
		s.apis = append(s.apis, api)
	} else {
		// The nearest-region router drops many session sockets; regional routers hold them.
		for _, region := range strings.Split(envOr(stream.RegionEnv, "us-east4,us-west1"), ",") {
			api, err := client.New(stream.Backend{Region: strings.TrimSpace(region)})
			if err != nil {
				log.Fatal(err)
			}
			s.apis = append(s.apis, api)
		}
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("/chat", s.chat)

	addr := ":" + envOr("PORT", "8080")
	srv := &http.Server{Addr: addr, Handler: cors(mux)}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdown)
	}()

	log.Printf("backend listening on %s (agent %s, orders api %s)", addr, agentName, ordersAPI)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
