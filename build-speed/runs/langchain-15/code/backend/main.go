package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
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

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	agentURL := strings.TrimRight(strings.TrimSpace(os.Getenv("AGENT_URL")), "/")
	if agentURL == "" {
		agentURL = "http://127.0.0.1:8081"
	}

	healthClient := &http.Client{Timeout: 3 * time.Second}
	chatClient := &http.Client{Timeout: 120 * time.Second}

	mux := http.NewServeMux()

	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
			return
		}
		req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, agentURL+"/health", nil)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_unavailable"})
			return
		}
		resp, err := healthClient.Do(req)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent_starting"})
			return
		}
		defer resp.Body.Close()
		io.Copy(io.Discard, resp.Body)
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

		var reqBody chatRequest
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&reqBody); err != nil {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid_json"})
			return
		}
		reqBody.Message = strings.TrimSpace(reqBody.Message)
		if reqBody.Message == "" {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message_required"})
			return
		}

		payload, err := json.Marshal(reqBody)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "marshal_error"})
			return
		}

		agentReq, err := http.NewRequestWithContext(r.Context(), http.MethodPost, agentURL+"/chat", bytes.NewReader(payload))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "request_build_error"})
			return
		}
		agentReq.Header.Set("Content-Type", "application/json")

		agentResp, err := chatClient.Do(agentReq)
		if err != nil {
			log.Printf("agent request failed: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_request_failed"})
			return
		}
		defer agentResp.Body.Close()

		respBytes, err := io.ReadAll(io.LimitReader(agentResp.Body, 4<<20))
		if err != nil {
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_read_failed"})
			return
		}

		if agentResp.StatusCode != http.StatusOK {
			log.Printf("agent returned %d: %s", agentResp.StatusCode, string(respBytes))
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_error"})
			return
		}

		var parsed chatResponse
		if err := json.Unmarshal(respBytes, &parsed); err != nil {
			log.Printf("agent response decode failed: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "agent_invalid_response"})
			return
		}
		writeJSON(w, http.StatusOK, parsed)
	})

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		log.Printf("Go backend listening on :%s (agent=%s)", port, agentURL)
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
	}()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)

	select {
	case err := <-errCh:
		log.Fatalf("server error: %v", err)
	case sig := <-sigCh:
		log.Printf("received signal %s, shutting down", sig)
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(ctx)
	}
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
