// Command backend serves the Kitebase support chat API in front of the eve agent server.
package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"time"
)

const turnTimeout = 180 * time.Second

type server struct {
	eveURL string
	client *http.Client
}

func main() {
	port := envOr("PORT", "8080")
	s := &server{
		eveURL: strings.TrimRight(envOr("EVE_URL", "http://127.0.0.1:3000"), "/"),
		client: &http.Client{},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.health)
	mux.HandleFunc("POST /chat", s.chat)

	if webPort, webDir := os.Getenv("WEB_PORT"), os.Getenv("WEB_DIR"); webPort != "" && webDir != "" {
		go serveWeb(webPort, webDir, envOr("BACKEND_URL", "http://localhost:"+port))
	}

	log.Printf("backend listening on :%s (eve at %s)", port, s.eveURL)
	log.Fatal(http.ListenAndServe(":"+port, withCORS(mux)))
}

// serveWeb serves the built React app, plus a /config.js that tells it where the backend is.
func serveWeb(port, dir, backendURL string) {
	config, _ := json.Marshal(map[string]string{"backendUrl": backendURL})
	files := http.FileServer(http.Dir(dir))
	mux := http.NewServeMux()
	mux.HandleFunc("GET /config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript")
		w.Header().Set("Cache-Control", "no-store")
		fmt.Fprintf(w, "window.KITEBASE_CONFIG = %s;\n", config)
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/" || r.URL.Path == "/index.html" {
			w.Header().Set("Cache-Control", "no-store")
		}
		files.ServeHTTP(w, r)
	})
	log.Printf("web app listening on :%s (backend at %s)", port, backendURL)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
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
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func (s *server) health(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	resp, err := s.client.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false, "error": "agent not ready"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) chat(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Message string `json:"message"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || strings.TrimSpace(body.Message) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), turnTimeout)
	defer cancel()

	var reply string
	var err error
	for attempt := 0; attempt < 3; attempt++ {
		if reply, err = s.ask(ctx, body.Message); err == nil || ctx.Err() != nil {
			break
		}
		log.Printf("chat attempt %d failed: %v", attempt+1, err)
	}
	if err != nil {
		log.Printf("chat failed: %v", err)
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"reply": reply})
}

// ask starts a new eve session with the message and returns the first turn's reply.
func (s *server) ask(ctx context.Context, message string) (string, error) {
	payload, _ := json.Marshal(map[string]any{"message": message})
	req, _ := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session", bytes.NewReader(payload))
	req.Header.Set("Content-Type", "application/json")
	resp, err := s.client.Do(req)
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	var created struct {
		SessionID string `json:"sessionId"`
	}
	raw, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode >= 300 || json.Unmarshal(raw, &created) != nil || created.SessionID == "" {
		return "", fmt.Errorf("create session: HTTP %d: %s", resp.StatusCode, raw)
	}
	defer s.endSession(created.SessionID)

	return s.readReply(ctx, created.SessionID)
}

type fact struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

type contentData struct {
	PartID string `json:"partId"`
	Kind   string `json:"kind"`
	Phase  string `json:"phase"`
	Value  any    `json:"value"`
}

type turnSettledData struct {
	Outcome string   `json:"outcome"`
	Reply   []string `json:"reply"`
	Error   *struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

// readReply follows the session stream, reconnecting from its cursor, until the first turn settles.
func (s *server) readReply(ctx context.Context, sessionID string) (string, error) {
	parts := map[string]string{}
	var replyOrder []string
	line := 0

	for {
		url := fmt.Sprintf("%s/eve/v1/session/%s/stream", s.eveURL, sessionID)
		if line > 0 {
			url += fmt.Sprintf("?startIndex=%d", line)
		}
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		resp, err := s.client.Do(req)
		if err != nil {
			return "", fmt.Errorf("stream: %w", err)
		}
		if resp.StatusCode != http.StatusOK {
			raw, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			return "", fmt.Errorf("stream: HTTP %d: %s", resp.StatusCode, raw)
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 1024*1024), 16*1024*1024)
		done := false
		var result string
		var resultErr error
		for scanner.Scan() {
			var rec struct {
				Eve   string `json:"$eve"`
				Facts []fact `json:"facts"`
			}
			if json.Unmarshal(scanner.Bytes(), &rec) != nil {
				continue
			}
			if rec.Eve == "stream.ended" {
				done, resultErr = true, errors.New("session ended before replying")
				break
			}
			if rec.Eve != "" {
				continue
			}
			// Event lines and progress records are both stored lines that the cursor counts.
			line++
			for _, f := range rec.Facts {
				switch f.Type {
				case "content.completed":
					var c contentData
					if json.Unmarshal(f.Data, &c) == nil && c.Kind == "text" {
						if v, ok := c.Value.(string); ok {
							parts[c.PartID] = v
							if c.Phase == "reply" {
								replyOrder = append(replyOrder, c.PartID)
							}
						}
					}
				case "turn.settled":
					var t turnSettledData
					_ = json.Unmarshal(f.Data, &t)
					done = true
					if t.Outcome != "completed" {
						msg := t.Outcome
						if t.Error != nil {
							msg = t.Error.Code + ": " + t.Error.Message
						}
						resultErr = fmt.Errorf("turn %s", msg)
					} else {
						ids := t.Reply
						if len(ids) == 0 {
							ids = replyOrder
						}
						var texts []string
						for _, id := range ids {
							if txt := strings.TrimSpace(parts[id]); txt != "" {
								texts = append(texts, txt)
							}
						}
						result = strings.Join(texts, "\n\n")
						if result == "" {
							resultErr = errors.New("empty reply")
						}
					}
				case "session.ended":
					if !done {
						done, resultErr = true, errors.New("session ended before replying")
					}
				}
			}
			if done {
				break
			}
		}
		resp.Body.Close()
		if done {
			return result, resultErr
		}
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
	}
}

func (s *server) endSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	req, _ := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session/"+sessionID+"/end", strings.NewReader("{}"))
	req.Header.Set("Content-Type", "application/json")
	if resp, err := s.client.Do(req); err == nil {
		resp.Body.Close()
	}
}
