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
	"path/filepath"
	"strings"
	"time"
)

type eveClient struct {
	baseURL  string
	user     string
	password string
	http     *http.Client
}

func (c *eveClient) request(ctx context.Context, method, path string, body any) (*http.Response, error) {
	var reader io.Reader
	if body != nil {
		data, err := json.Marshal(body)
		if err != nil {
			return nil, err
		}
		reader = bytes.NewReader(data)
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, reader)
	if err != nil {
		return nil, err
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	req.SetBasicAuth(c.user, c.password)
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
	return resp.StatusCode == http.StatusOK
}

type fact struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

type streamLine struct {
	Facts []fact `json:"facts"`
}

type contentCompleted struct {
	PartID string `json:"partId"`
	Kind   string `json:"kind"`
	Phase  string `json:"phase"`
	Value  any    `json:"value"`
}

type turnSettled struct {
	Outcome string   `json:"outcome"`
	Reply   []string `json:"reply"`
	Error   *struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

// ask runs one question in a fresh eve session and returns the whole reply.
func (c *eveClient) ask(ctx context.Context, message string) (string, error) {
	resp, err := c.request(ctx, http.MethodPost, "/eve/v1/session", map[string]any{"message": message})
	if err != nil {
		return "", err
	}
	var created struct {
		OK        bool   `json:"ok"`
		SessionID string `json:"sessionId"`
		Error     string `json:"error"`
	}
	err = json.NewDecoder(resp.Body).Decode(&created)
	resp.Body.Close()
	if err != nil {
		return "", fmt.Errorf("create session: %w", err)
	}
	if created.SessionID == "" {
		return "", fmt.Errorf("create session: HTTP %d %s", resp.StatusCode, created.Error)
	}
	defer func() {
		endCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if r, err := c.request(endCtx, http.MethodPost, "/eve/v1/session/"+created.SessionID+"/end", map[string]any{}); err == nil {
			r.Body.Close()
		}
	}()

	parts := map[string]contentCompleted{}
	var order []string
	for attempt := 0; attempt < 20; attempt++ {
		reply, done, err := c.follow(ctx, created.SessionID, parts, &order)
		if done || err != nil {
			return reply, err
		}
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		time.Sleep(200 * time.Millisecond)
	}
	return "", errors.New("stream ended before the turn settled")
}

func (c *eveClient) follow(ctx context.Context, sessionID string, parts map[string]contentCompleted, order *[]string) (string, bool, error) {
	resp, err := c.request(ctx, http.MethodGet, "/eve/v1/session/"+sessionID+"/stream", nil)
	if err != nil {
		return "", false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(resp.Body)
		return "", false, fmt.Errorf("stream: HTTP %d %s", resp.StatusCode, body)
	}
	scanner := bufio.NewScanner(resp.Body)
	scanner.Buffer(make([]byte, 1024*1024), 16*1024*1024)
	for scanner.Scan() {
		var line streamLine
		if err := json.Unmarshal(scanner.Bytes(), &line); err != nil || len(line.Facts) == 0 {
			continue
		}
		for _, f := range line.Facts {
			switch f.Type {
			case "content.completed":
				var part contentCompleted
				if json.Unmarshal(f.Data, &part) == nil && part.Kind == "text" {
					if _, seen := parts[part.PartID]; !seen {
						*order = append(*order, part.PartID)
					}
					parts[part.PartID] = part
				}
			case "turn.settled":
				var settled turnSettled
				if err := json.Unmarshal(f.Data, &settled); err != nil {
					return "", true, err
				}
				if settled.Outcome != "completed" {
					msg := settled.Outcome
					if settled.Error != nil {
						msg += ": " + settled.Error.Code + " " + settled.Error.Message
					}
					return "", true, fmt.Errorf("turn %s", msg)
				}
				return assemble(settled.Reply, parts, *order), true, nil
			case "session.ended":
				return "", true, errors.New("session ended before the turn settled")
			}
		}
	}
	return "", false, scanner.Err()
}

func assemble(replyIDs []string, parts map[string]contentCompleted, order []string) string {
	var texts []string
	for _, id := range replyIDs {
		if p, ok := parts[id]; ok {
			if s, ok := p.Value.(string); ok && strings.TrimSpace(s) != "" {
				texts = append(texts, s)
			}
		}
	}
	if len(texts) == 0 {
		for _, id := range order {
			p := parts[id]
			if s, ok := p.Value.(string); ok && p.Phase == "reply" && strings.TrimSpace(s) != "" {
				texts = append(texts, s)
			}
		}
	}
	return strings.TrimSpace(strings.Join(texts, "\n\n"))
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
		var body struct {
			Message string `json:"message"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil || strings.TrimSpace(body.Message) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "message is required"})
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 170*time.Second)
		defer cancel()
		var reply string
		var err error
		for attempt := 0; attempt < 2; attempt++ {
			reply, err = eve.ask(ctx, body.Message)
			if err == nil && reply != "" {
				break
			}
			log.Printf("chat attempt %d failed: reply=%q err=%v", attempt+1, reply, err)
			if ctx.Err() != nil {
				break
			}
		}
		if err != nil {
			writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"reply": reply})
	})
	return withCORS(mux)
}

// webHandler serves the built React app and a runtime config telling it where the backend is.
func webHandler(dir, backendURL string) http.Handler {
	files := http.FileServer(http.Dir(dir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/config.js" {
			w.Header().Set("Content-Type", "application/javascript")
			w.Header().Set("Cache-Control", "no-store")
			cfg, _ := json.Marshal(map[string]string{"backendUrl": backendURL})
			fmt.Fprintf(w, "window.KITEBASE_CONFIG = %s;\n", cfg)
			return
		}
		if _, err := os.Stat(filepath.Join(dir, filepath.Clean(r.URL.Path))); err != nil || r.URL.Path == "/" {
			w.Header().Set("Cache-Control", "no-store")
			http.ServeFile(w, r, filepath.Join(dir, "index.html"))
			return
		}
		files.ServeHTTP(w, r)
	})
}

func main() {
	port := envOr("PORT", "8080")
	eve := &eveClient{
		baseURL:  strings.TrimRight(envOr("EVE_URL", "http://127.0.0.1:3000"), "/"),
		user:     os.Getenv("EVE_BACKEND_USER"),
		password: os.Getenv("EVE_BACKEND_PASSWORD"),
		http:     &http.Client{},
	}

	if webPort := os.Getenv("WEB_PORT"); webPort != "" {
		webDir := envOr("WEB_DIR", "web/dist")
		backendURL := envOr("BACKEND_URL", "http://localhost:"+port)
		go func() {
			log.Printf("web app on :%s from %s", webPort, webDir)
			log.Fatal(http.ListenAndServe(":"+webPort, webHandler(webDir, backendURL)))
		}()
	}

	log.Printf("backend on :%s, eve at %s", port, eve.baseURL)
	log.Fatal(http.ListenAndServe(":"+port, apiHandler(eve)))
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
