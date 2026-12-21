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
	Message        string `json:"message"`
	ConversationID string `json:"conversation_id,omitempty"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type errorResponse struct {
	Error string `json:"error"`
}

func newAgentClient(agentSocket string) (*http.Client, string) {
	if agentSocket != "" {
		transport := &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var d net.Dialer
				return d.DialContext(ctx, "unix", agentSocket)
			},
			MaxIdleConns:    32,
			IdleConnTimeout: 90 * time.Second,
		}
		return &http.Client{
			Transport: transport,
			Timeout:   150 * time.Second,
		}, "http://unix"
	}

	agentURL := strings.TrimRight(os.Getenv("AGENT_URL"), "/")
	if agentURL == "" {
		agentURL = "http://127.0.0.1:8081"
	}
	return &http.Client{
		Timeout: 150 * time.Second,
	}, agentURL
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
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

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	agentSocket := os.Getenv("AGENT_SOCKET")
	agentClient, agentBaseURL := newAgentClient(agentSocket)

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
			return
		}

		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, agentBaseURL+"/health", nil)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_request_error"})
			return
		}
		resp, err := agentClient.Do(req)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_unavailable"})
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

		defer r.Body.Close()
		var incoming chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&incoming); err != nil {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid_json"})
			return
		}

		incoming.Message = strings.TrimSpace(incoming.Message)
		if incoming.Message == "" {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "empty_message"})
			return
		}

		bodyBytes, err := json.Marshal(incoming)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "marshal_error"})
			return
		}

		ctx, cancel := context.WithTimeout(r.Context(), 140*time.Second)
		defer cancel()

		req, err := http.NewRequestWithContext(ctx, http.MethodPost, agentBaseURL+"/chat", bytes.NewReader(bodyBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "agent_request_error"})
			return
		}
		req.Header.Set("Content-Type", "application/json")

		resp, err := agentClient.Do(req)
		if err != nil {
			log.Printf("agent call failed: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_unreachable"})
			return
		}
		defer resp.Body.Close()

		respBytes, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		if err != nil {
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_read_error"})
			return
		}

		if resp.StatusCode != http.StatusOK {
			log.Printf("agent returned HTTP %d: %s", resp.StatusCode, string(respBytes))
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_error"})
			return
		}

		var agentResp chatResponse
		if err := json.Unmarshal(respBytes, &agentResp); err != nil {
			log.Printf("failed to parse agent response: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "invalid_agent_response"})
			return
		}

		writeJSON(w, http.StatusOK, agentResp)
	})

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		log.Printf("Kitebase Go backend listening on :%s (agent=%s)", port, agentBaseURL)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("server failed: %v", err)
		}
	}()

	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = server.Shutdown(ctx)
}
