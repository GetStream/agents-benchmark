// Command backend is the Kitebase support HTTP API. It forwards each chat
// message to the LangChain agent service listening on a Unix socket.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"time"
)

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	sock := os.Getenv("AGENT_SOCKET")
	if sock == "" {
		log.Fatal("AGENT_SOCKET is required")
	}

	agent := &http.Client{
		Timeout: 5 * time.Minute,
		Transport: &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var d net.Dialer
				return d.DialContext(ctx, "unix", sock)
			},
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		resp, err := agent.Get("http://agent/health")
		if err != nil {
			http.Error(w, "agent not ready", http.StatusServiceUnavailable)
			return
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			http.Error(w, "agent not ready", http.StatusServiceUnavailable)
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("POST /chat", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Message string `json:"message"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil || req.Message == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "message is required"})
			return
		}
		body, _ := json.Marshal(req)
		var out struct {
			Reply string `json:"reply"`
		}
		var lastErr error
		for attempt := 0; attempt < 2; attempt++ {
			resp, err := agent.Post("http://agent/chat", "application/json", bytes.NewReader(body))
			if err != nil {
				lastErr = err
				continue
			}
			data, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			if resp.StatusCode != http.StatusOK {
				lastErr = &agentError{resp.StatusCode, string(data)}
				continue
			}
			if err := json.Unmarshal(data, &out); err != nil {
				lastErr = err
				continue
			}
			writeJSON(w, http.StatusOK, out)
			return
		}
		log.Printf("chat failed: %v", lastErr)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "agent unavailable"})
	})

	if webPort, webDir := os.Getenv("WEB_PORT"), os.Getenv("WEB_DIR"); webPort != "" && webDir != "" {
		go serveWeb(webPort, webDir, os.Getenv("BACKEND_URL"))
	}

	log.Printf("backend listening on :%s", port)
	log.Fatal(http.ListenAndServe(":"+port, cors(mux)))
}

// serveWeb serves the built React app and a /config.js carrying the backend URL.
func serveWeb(port, dir, backendURL string) {
	cfg, _ := json.Marshal(map[string]string{"backendUrl": backendURL})
	mux := http.NewServeMux()
	mux.HandleFunc("GET /config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript")
		w.Header().Set("Cache-Control", "no-store")
		w.Write([]byte("window.KITEBASE_CONFIG = " + string(cfg) + ";\n"))
	})
	mux.Handle("/", http.FileServer(http.Dir(dir)))
	log.Printf("web listening on :%s", port)
	log.Fatal(http.ListenAndServe(":"+port, mux))
}

type agentError struct {
	status int
	body   string
}

func (e *agentError) Error() string { return http.StatusText(e.status) + ": " + e.body }

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func cors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}
