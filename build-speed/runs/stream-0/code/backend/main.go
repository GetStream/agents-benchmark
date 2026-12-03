// Command backend is the Kitebase support agent's HTTP backend. Each POST /chat opens a new
// Stream Agents session on the synced kitebase-stream0 agent, asks it the message and returns
// the whole reply. get_order_status runs here, in this process, over the session's socket.
package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/GetStream/Vision-Agents/sdks/go/agents"
	"github.com/GetStream/Vision-Agents/sdks/go/tools"
)

const agentName = "kitebase-stream0"

var (
	agentDir     = envOr("AGENT_DIR", "../agents/"+agentName)
	ordersAPIURL = strings.TrimRight(envOr("ORDERS_API_URL", "http://127.0.0.1:8090"), "/")
	httpClient   = &http.Client{Timeout: 15 * time.Second}
	debug        = os.Getenv("KITEBASE_DEBUG") != ""
)

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

// GetOrderStatus is get_order_status(order_id). Its argument is named order_number on the
// wire: the router refuses an argument ending in _id unless the customer's message also says
// "order", and customers write "Where is ORD-1001?".
type GetOrderStatus struct {
	OrderID string `json:"order_number" schema:"the order ID the customer gave, exactly as written, e.g. ORD-1001"`
}

func (GetOrderStatus) Name() string { return "get_order_status" }
func (GetOrderStatus) Description() string {
	return "Look up the status, carrier, tracking number and estimated delivery of one Kitebase store order by its order number (like ORD-1001). Only for questions about a specific order."
}

func (g GetOrderStatus) Run(ctx context.Context) (any, error) {
	id := strings.ToUpper(strings.TrimSpace(g.OrderID))
	log.Printf("get_order_status(%q)", g.OrderID)
	if id == "" {
		return map[string]any{"error": "order_id is required"}, nil
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, ordersAPIURL+"/orders/"+url.PathEscape(id), nil)
	if err != nil {
		return nil, errors.New("the orders service could not be reached")
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		log.Printf("get_order_status %s: %v", id, err)
		return nil, errors.New("the orders service could not be reached")
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	switch resp.StatusCode {
	case http.StatusOK:
		var order map[string]any
		if err := json.Unmarshal(body, &order); err != nil {
			return nil, errors.New("the orders service answered with something unreadable")
		}
		delete(order, "customer_email")
		delete(order, "customer_name")
		delete(order, "shipping_address")
		return order, nil
	case http.StatusNotFound:
		return map[string]any{"order_id": id, "error": "order_not_found"}, nil
	default:
		return nil, fmt.Errorf("the orders service answered %d", resp.StatusCode)
	}
}

func newID() string {
	b := make([]byte, 12)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func ask(ctx context.Context, message string) (string, error) {
	agent, err := agents.New(agents.Options{
		Name:  agentName,
		Dir:   agentDir,
		Tools: []tools.Tool{GetOrderStatus{}},
	})
	if err != nil {
		return "", err
	}
	session, err := agent.Sessions.Create(ctx, agents.SessionOptions{
		AgentID:   "kitebase-web-" + newID(),
		Incognito: true,
	})
	if err != nil {
		return "", fmt.Errorf("opening session: %w", err)
	}
	defer session.Close(context.WithoutCancel(ctx))

	if _, err := session.Responses.Create(ctx, message); err != nil {
		return "", fmt.Errorf("asking: %w", err)
	}
	var reply strings.Builder
	var lastErr string
	for {
		select {
		case <-ctx.Done():
			if reply.Len() > 0 {
				return reply.String(), nil
			}
			return "", ctx.Err()
		case event, ok := <-session.Events():
			if !ok {
				if reply.Len() > 0 {
					return reply.String(), nil
				}
				return "", fmt.Errorf("session ended without a reply %s", lastErr)
			}
			if debug && event.Kind != "response_delta" {
				log.Printf("event %s text=%q pending=%v error=%q", event.Kind, event.Text, event.PendingWork, event.Error)
				if strings.HasPrefix(event.Kind, "tool") {
					frame, _ := json.Marshal(event.Frame)
					log.Printf("  frame %s", frame)
				}
			}
			switch event.Kind {
			case "response_delta":
				reply.WriteString(event.Text)
			case "error":
				lastErr = event.Error
				log.Printf("session error: %s", event.Error)
			case "responded":
				if event.PendingWork {
					reply.Reset()
					continue
				}
				if strings.TrimSpace(event.Text) != "" {
					return event.Text, nil
				}
				if strings.TrimSpace(reply.String()) != "" {
					return reply.String(), nil
				}
			}
		}
	}
}

// plain drops markdown emphasis, which the web and iOS chats show as text.
func plain(reply string) string {
	reply = strings.ReplaceAll(reply, "**", "")
	reply = strings.ReplaceAll(reply, "__", "")
	reply = strings.ReplaceAll(reply, "`", "")
	return strings.TrimSpace(reply)
}

func withCORS(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		h.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func serveWeb(port, dir, backendURL string) {
	config, _ := json.Marshal(backendURL)
	files := http.FileServer(http.Dir(dir))
	mux := http.NewServeMux()
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript")
		w.Header().Set("Cache-Control", "no-store")
		fmt.Fprintf(w, "window.BACKEND_URL = %s;\n", config)
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if _, err := os.Stat(filepath.Join(dir, filepath.Clean(r.URL.Path))); err != nil {
			http.ServeFile(w, r, filepath.Join(dir, "index.html"))
			return
		}
		files.ServeHTTP(w, r)
	})
	log.Printf("web app on :%s from %s, calling %s", port, dir, backendURL)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}

func main() {
	if debug {
		slog.SetLogLoggerLevel(slog.LevelDebug)
	}
	if _, err := agents.Load(agentDir); err != nil {
		log.Fatalf("loading agent folder %s: %v", agentDir, err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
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
		var reply string
		var err error
		for attempt := 0; attempt < 2; attempt++ {
			ctx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
			reply, err = ask(ctx, in.Message)
			cancel()
			if err == nil && strings.TrimSpace(reply) != "" {
				break
			}
			log.Printf("chat attempt %d failed: %v", attempt+1, err)
		}
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"reply": plain(reply)})
	})
	if webPort := os.Getenv("WEB_PORT"); webPort != "" {
		go serveWeb(webPort, envOr("WEB_DIR", "../web/dist"), envOr("BACKEND_URL", "http://localhost:"+envOr("PORT", "8080")))
	}
	port := envOr("PORT", "8080")
	log.Printf("backend listening on :%s (orders API %s)", port, ordersAPIURL)
	log.Fatal(http.ListenAndServe(":"+port, withCORS(mux)))
}
