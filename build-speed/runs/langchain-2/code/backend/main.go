package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

var agentClient *http.Client

func main() {
	port := envOr("PORT", "8080")
	webPort := os.Getenv("WEB_PORT")
	socket := os.Getenv("AGENT_SOCKET")
	if socket == "" {
		log.Fatal("AGENT_SOCKET is required")
	}
	agentClient = &http.Client{
		Timeout: 3 * time.Minute,
		Transport: &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var d net.Dialer
				return d.DialContext(ctx, "unix", socket)
			},
		},
	}

	api := http.NewServeMux()
	api.HandleFunc("/health", handleHealth)
	api.HandleFunc("/chat", handleChat)

	if webPort != "" {
		go serveWeb(webPort)
	}
	log.Printf("backend listening on :%s", port)
	log.Fatal(http.ListenAndServe(":"+port, cors(api)))
}

func envOr(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}

func cors(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		h.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(v)
}

func handleHealth(w http.ResponseWriter, r *http.Request) {
	resp, err := agentClient.Get("http://agent/health")
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "agent_unavailable"})
		return
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "agent_unavailable"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method_not_allowed"})
		return
	}
	var req struct {
		Message string `json:"message"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil || strings.TrimSpace(req.Message) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message_required"})
		return
	}
	reply, err := askAgent(req.Message)
	if err != nil {
		log.Printf("chat error: %v", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "agent_error"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"reply": reply})
}

func askAgent(message string) (string, error) {
	body, _ := json.Marshal(map[string]string{"message": message})
	var lastErr error
	for attempt := 0; attempt < 2; attempt++ {
		resp, err := agentClient.Post("http://agent/chat", "application/json", bytes.NewReader(body))
		if err != nil {
			lastErr = err
			continue
		}
		data, _ := io.ReadAll(resp.Body)
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			lastErr = fmt.Errorf("agent status %d: %s", resp.StatusCode, data)
			continue
		}
		var out struct {
			Reply string `json:"reply"`
		}
		if err := json.Unmarshal(data, &out); err != nil {
			lastErr = err
			continue
		}
		return out.Reply, nil
	}
	return "", lastErr
}

func serveWeb(port string) {
	dist := envOr("WEB_DIST", "web/dist")
	backendURL := envOr("BACKEND_URL", "http://localhost:"+envOr("PORT", "8080"))
	files := http.FileServer(http.Dir(dist))
	mux := http.NewServeMux()
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript")
		w.Header().Set("Cache-Control", "no-store")
		b, _ := json.Marshal(backendURL)
		fmt.Fprintf(w, "window.BACKEND_URL = %s;\n", b)
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		p := filepath.Join(dist, filepath.Clean("/"+r.URL.Path))
		if st, err := os.Stat(p); err != nil || st.IsDir() {
			w.Header().Set("Cache-Control", "no-store")
			http.ServeFile(w, r, filepath.Join(dist, "index.html"))
			return
		}
		files.ServeHTTP(w, r)
	})
	log.Printf("web listening on :%s", port)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}
