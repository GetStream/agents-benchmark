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
	"os/signal"
	"strings"
	"syscall"
	"time"
)

type chatRequest struct {
	Message   string `json:"message"`
	SessionID string `json:"session_id,omitempty"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type errorResponse struct {
	Error string `json:"error"`
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func buildAgentClient() (*http.Client, string) {
	udsPath := strings.TrimSpace(os.Getenv("AGENT_UDS"))
	if udsPath != "" {
		transport := &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var d net.Dialer
				return d.DialContext(ctx, "unix", udsPath)
			},
			MaxIdleConns:    32,
			IdleConnTimeout: 90 * time.Second,
		}
		return &http.Client{
			Transport: transport,
			Timeout:   150 * time.Second,
		}, "http://unix"
	}

	baseURL := strings.TrimRight(strings.TrimSpace(os.Getenv("AGENT_URL")), "/")
	if baseURL == "" {
		baseURL = "http://127.0.0.1:8000"
	}
	return &http.Client{
		Timeout: 150 * time.Second,
	}, baseURL
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}

	agentClient, agentBase := buildAgentClient()

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, agentBase+"/health", nil)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_unavailable"})
			return
		}
		resp, err := agentClient.Do(req)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_starting"})
			return
		}
		defer resp.Body.Close()
		_, _ = io.Copy(io.Discard, resp.Body)

		if resp.StatusCode != http.StatusOK {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_not_ready"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})

	mux.HandleFunc("/chat", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
			return
		}
		var payload chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&payload); err != nil {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid_json"})
			return
		}
		payload.Message = strings.TrimSpace(payload.Message)
		if payload.Message == "" {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "empty_message"})
			return
		}

		bodyBytes, err := json.Marshal(payload)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "marshal_failed"})
			return
		}

		req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, agentBase+"/chat", bytes.NewReader(bodyBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "request_build_failed"})
			return
		}
		req.Header.Set("Content-Type", "application/json")

		resp, err := agentClient.Do(req)
		if err != nil {
			log.Printf("agent request failed: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_request_failed"})
			return
		}
		defer resp.Body.Close()

		respBody, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		if err != nil {
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_read_failed"})
			return
		}
		if resp.StatusCode != http.StatusOK {
			log.Printf("agent returned HTTP %d: %s", resp.StatusCode, string(respBody))
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_error"})
			return
		}

		var agentResp chatResponse
		if err := json.Unmarshal(respBody, &agentResp); err != nil {
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "invalid_agent_response"})
			return
		}
		writeJSON(w, http.StatusOK, agentResp)
	})

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		sigCh := make(chan os.Signal, 1)
		signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
		<-sigCh
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
	}()

	log.Printf("Kitebase Go backend listening on :%s", port)
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("server failed: %v", err)
	}
}
