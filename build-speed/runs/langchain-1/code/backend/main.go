// Command backend is the Kitebase support HTTP API. It forwards each chat
// message to the LangChain agent service and, when WEB_PORT is set, also
// serves the built React web chat.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"sync/atomic"
	"time"
)

type chatRequest struct {
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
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

type server struct {
	agentURL string
	client   *http.Client
	ready    atomic.Bool
}

func (s *server) agentHealthy() bool {
	c := http.Client{Timeout: 2 * time.Second}
	resp, err := c.Get(s.agentURL + "/health")
	if err != nil {
		return false
	}
	resp.Body.Close()
	return resp.StatusCode == http.StatusOK
}

func (s *server) health(w http.ResponseWriter, r *http.Request) {
	if !s.ready.Load() {
		if !s.agentHealthy() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "starting"})
			return
		}
		s.ready.Store(true)
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) chat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
		return
	}
	var req chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil || strings.TrimSpace(req.Message) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message_required"})
		return
	}

	var reply string
	var err error
	for attempt := 0; attempt < 3; attempt++ {
		if reply, err = s.askAgent(req.Message); err == nil {
			break
		}
		log.Printf("agent attempt %d failed: %v", attempt+1, err)
		time.Sleep(time.Duration(attempt+1) * time.Second)
	}
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "agent_unavailable"})
		return
	}
	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) askAgent(message string) (string, error) {
	body, _ := json.Marshal(chatRequest{Message: message})
	resp, err := s.client.Post(s.agentURL+"/chat", "application/json", bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		b, _ := io.ReadAll(resp.Body)
		return "", fmt.Errorf("agent status %d: %s", resp.StatusCode, b)
	}
	var out chatResponse
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return "", err
	}
	if strings.TrimSpace(out.Reply) == "" {
		return "", fmt.Errorf("empty reply")
	}
	return out.Reply, nil
}

func webHandler(dir, backendURL string) http.Handler {
	files := http.FileServer(http.Dir(dir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/config.js" {
			w.Header().Set("Content-Type", "application/javascript")
			w.Header().Set("Cache-Control", "no-store")
			b, _ := json.Marshal(backendURL)
			fmt.Fprintf(w, "window.BACKEND_URL = %s;\n", b)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		files.ServeHTTP(w, r)
	})
}

func main() {
	port := env("PORT", "8080")
	s := &server{
		agentURL: strings.TrimRight(env("AGENT_URL", "http://127.0.0.1:8787"), "/"),
		client:   &http.Client{Timeout: 150 * time.Second},
	}

	if webPort := os.Getenv("WEB_PORT"); webPort != "" {
		dir := env("WEB_DIR", "web/dist")
		backendURL := env("BACKEND_URL", "http://localhost:"+port)
		go func() {
			log.Printf("web listening on :%s (serving %s)", webPort, dir)
			log.Fatal(http.ListenAndServe(":"+webPort, webHandler(dir, backendURL)))
		}()
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", s.health)
	mux.HandleFunc("/chat", s.chat)
	log.Printf("backend listening on :%s (agent %s)", port, s.agentURL)
	log.Fatal(http.ListenAndServe(":"+port, cors(mux)))
}
