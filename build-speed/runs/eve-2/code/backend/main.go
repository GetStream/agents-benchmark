// Command backend is the Kitebase support API. It forwards each chat message to
// the eve agent as a new session and returns the agent's whole reply. With
// -web-dir and WEB_PORT set, it also serves the built web chat.
package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type eveClient struct {
	baseURL  string
	username string
	password string
	http     *http.Client
}

func (c *eveClient) do(ctx context.Context, method, path string, body any) (*http.Response, error) {
	var reader *bytes.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return nil, err
		}
		reader = bytes.NewReader(b)
	} else {
		reader = bytes.NewReader(nil)
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, reader)
	if err != nil {
		return nil, err
	}
	req.SetBasicAuth(c.username, c.password)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	return c.http.Do(req)
}

func (c *eveClient) healthy(ctx context.Context) bool {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+"/eve/v1/health", nil)
	if err != nil {
		return false
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	var body struct {
		OK bool `json:"ok"`
	}
	return resp.StatusCode == http.StatusOK && json.NewDecoder(resp.Body).Decode(&body) == nil && body.OK
}

type fact struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

type streamLine struct {
	Eve   string `json:"$eve"`
	Facts []fact `json:"facts"`
}

// ask runs one message as a fresh eve session and returns the reply text.
func (c *eveClient) ask(ctx context.Context, message string) (string, error) {
	resp, err := c.do(ctx, http.MethodPost, "/eve/v1/session", map[string]any{"message": message})
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	var created struct {
		OK        bool   `json:"ok"`
		SessionID string `json:"sessionId"`
	}
	err = json.NewDecoder(resp.Body).Decode(&created)
	resp.Body.Close()
	if err != nil || created.SessionID == "" {
		return "", fmt.Errorf("create session: HTTP %d", resp.StatusCode)
	}
	defer func() {
		endCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if r, err := c.do(endCtx, http.MethodPost, "/eve/v1/session/"+created.SessionID+"/end", map[string]any{}); err == nil {
			r.Body.Close()
		}
	}()
	return c.readReply(ctx, created.SessionID)
}

func (c *eveClient) readReply(ctx context.Context, sessionID string) (string, error) {
	parts := map[string]string{}
	var order []string
	cursor := 0
	for attempt := 0; attempt < 20; attempt++ {
		path := "/eve/v1/session/" + sessionID + "/stream"
		if cursor > 0 {
			path += fmt.Sprintf("?startIndex=%d", cursor)
		}
		resp, err := c.do(ctx, http.MethodGet, path, nil)
		if err != nil {
			return "", fmt.Errorf("stream: %w", err)
		}
		if resp.StatusCode != http.StatusOK {
			resp.Body.Close()
			return "", fmt.Errorf("stream: HTTP %d", resp.StatusCode)
		}
		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 0, 1<<20), 16<<20)
		for scanner.Scan() {
			line := scanner.Bytes()
			var sl streamLine
			if err := json.Unmarshal(line, &sl); err != nil {
				continue
			}
			if sl.Eve != "" {
				switch sl.Eve {
				case "stream.ended":
					resp.Body.Close()
					return finish(parts, order, nil)
				}
				continue
			}
			cursor++
			if sl.Facts == nil {
				continue // progress record
			}
			for _, f := range sl.Facts {
				switch f.Type {
				case "content.completed":
					var d struct {
						Kind   string `json:"kind"`
						PartID string `json:"partId"`
						Phase  string `json:"phase"`
						Value  any    `json:"value"`
					}
					if json.Unmarshal(f.Data, &d) == nil && d.Kind == "text" {
						if s, ok := d.Value.(string); ok {
							parts[d.PartID] = s
						}
					}
				case "turn.settled":
					var d struct {
						Outcome string   `json:"outcome"`
						Reply   []string `json:"reply"`
						Error   *struct {
							Code    string `json:"code"`
							Message string `json:"message"`
						} `json:"error"`
					}
					_ = json.Unmarshal(f.Data, &d)
					resp.Body.Close()
					if d.Outcome != "completed" {
						msg := d.Outcome
						if d.Error != nil {
							msg += ": " + d.Error.Code + " " + d.Error.Message
						}
						return "", errors.New("turn " + msg)
					}
					order = d.Reply
					return finish(parts, order, nil)
				case "turn.paused":
					resp.Body.Close()
					return "", errors.New("turn paused waiting for input")
				case "session.ended":
					resp.Body.Close()
					return finish(parts, order, errors.New("session ended before a reply"))
				}
			}
		}
		resp.Body.Close()
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
	}
	return "", errors.New("stream did not settle")
}

func finish(parts map[string]string, order []string, fallback error) (string, error) {
	var texts []string
	for _, id := range order {
		if t := strings.TrimSpace(parts[id]); t != "" {
			texts = append(texts, t)
		}
	}
	if len(texts) == 0 {
		if fallback != nil {
			return "", fallback
		}
		return "", errors.New("agent returned no reply")
	}
	return strings.Join(texts, "\n\n"), nil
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

func apiHandler(eve *eveClient) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
		defer cancel()
		if !eve.healthy(ctx) {
			writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	})
	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Message string `json:"message"`
		}
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(&req); err != nil || strings.TrimSpace(req.Message) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "message is required"})
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 170*time.Second)
		defer cancel()
		var reply string
		var err error
		for attempt := 0; attempt < 2; attempt++ {
			reply, err = eve.ask(ctx, req.Message)
			if err == nil || ctx.Err() != nil {
				break
			}
			log.Printf("chat attempt %d failed: %v", attempt+1, err)
		}
		if err != nil {
			log.Printf("chat failed: %v", err)
			writeJSON(w, http.StatusBadGateway, map[string]any{"error": "the agent could not answer"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"reply": reply})
	})
	return withCORS(mux)
}

func webHandler(dir, backendURL string) http.Handler {
	files := http.FileServer(http.Dir(dir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/config.js" {
			w.Header().Set("Content-Type", "application/javascript")
			w.Header().Set("Cache-Control", "no-store")
			b, _ := json.Marshal(backendURL)
			fmt.Fprintf(w, "window.KITEBASE_BACKEND_URL = %s;\n", b)
			return
		}
		if _, err := os.Stat(filepath.Join(dir, filepath.Clean(r.URL.Path))); err != nil {
			r.URL.Path = "/"
		}
		w.Header().Set("Cache-Control", "no-store")
		files.ServeHTTP(w, r)
	})
}

func main() {
	webDir := flag.String("web-dir", "", "directory of the built web chat to serve on WEB_PORT")
	flag.Parse()

	port := envOr("PORT", "8080")
	eve := &eveClient{
		baseURL:  strings.TrimRight(envOr("EVE_URL", "http://127.0.0.1:3000"), "/"),
		username: "kitebase-backend",
		password: os.Getenv("EVE_BACKEND_SECRET"),
		http:     &http.Client{},
	}

	errc := make(chan error, 2)
	go func() {
		log.Printf("backend listening on :%s", port)
		errc <- http.ListenAndServe(":"+port, apiHandler(eve))
	}()
	if webPort := os.Getenv("WEB_PORT"); *webDir != "" && webPort != "" {
		backendURL := envOr("BACKEND_URL", "http://localhost:"+port)
		go func() {
			log.Printf("web app listening on :%s", webPort)
			errc <- http.ListenAndServe(":"+webPort, webHandler(*webDir, backendURL))
		}()
	}
	log.Fatal(<-errc)
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
