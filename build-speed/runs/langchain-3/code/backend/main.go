package main

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"time"
)

type HistoryMessage struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

type ChatRequest struct {
	Message string           `json:"message"`
	History []HistoryMessage `json:"history,omitempty"`
}

type ChatResponse struct {
	Reply string `json:"reply"`
}

type ErrorResponse struct {
	Error string `json:"error"`
}

func withCORS(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next(w, r)
	}
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	agentURL := strings.TrimRight(strings.TrimSpace(os.Getenv("AGENT_URL")), "/")
	if agentURL == "" {
		agentURL = "http://127.0.0.1:8091"
	}

	healthClient := &http.Client{Timeout: 2 * time.Second}
	chatClient := &http.Client{Timeout: 120 * time.Second}

	mux := http.NewServeMux()

	mux.HandleFunc("/health", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, ErrorResponse{Error: "method not allowed"})
			return
		}
		req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, agentURL+"/health", nil)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, ErrorResponse{Error: "agent health request failed"})
			return
		}
		resp, err := healthClient.Do(req)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, ErrorResponse{Error: "agent not ready"})
			return
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			writeJSON(w, http.StatusServiceUnavailable, ErrorResponse{Error: "agent unhealthy"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	}))

	mux.HandleFunc("/chat", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, ErrorResponse{Error: "method not allowed"})
			return
		}

		var chatReq ChatRequest
		dec := json.NewDecoder(io.LimitReader(r.Body, 1<<20))
		if err := dec.Decode(&chatReq); err != nil {
			writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid JSON body"})
			return
		}
		chatReq.Message = strings.TrimSpace(chatReq.Message)
		if chatReq.Message == "" {
			writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "message is required"})
			return
		}

		bodyBytes, err := json.Marshal(chatReq)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to marshal request"})
			return
		}

		ctx, cancel := context.WithTimeout(r.Context(), 115*time.Second)
		defer cancel()

		upstreamReq, err := http.NewRequestWithContext(ctx, http.MethodPost, agentURL+"/chat", bytes.NewReader(bodyBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to create upstream request"})
			return
		}
		upstreamReq.Header.Set("Content-Type", "application/json")

		resp, err := chatClient.Do(upstreamReq)
		if err != nil {
			log.Printf("agent request error: %v", err)
			writeJSON(w, http.StatusBadGateway, ErrorResponse{Error: "failed to reach support agent"})
			return
		}
		defer resp.Body.Close()

		respBody, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
		if err != nil {
			writeJSON(w, http.StatusBadGateway, ErrorResponse{Error: "failed to read agent response"})
			return
		}

		if resp.StatusCode != http.StatusOK {
			log.Printf("agent returned status %d: %s", resp.StatusCode, string(respBody))
			writeJSON(w, http.StatusBadGateway, ErrorResponse{Error: "support agent returned an error"})
			return
		}

		var chatResp ChatResponse
		if err := json.Unmarshal(respBody, &chatResp); err != nil || strings.TrimSpace(chatResp.Reply) == "" {
			log.Printf("invalid agent response: %s", string(respBody))
			writeJSON(w, http.StatusBadGateway, ErrorResponse{Error: "invalid agent response"})
			return
		}

		writeJSON(w, http.StatusOK, chatResp)
	}))

	addr := ":" + port
	server := &http.Server{
		Addr:              addr,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("Kitebase Go backend listening on %s (agent=%s)", addr, agentURL)
	if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("server failed: %v", err)
	}
}
