package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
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
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type errorResponse struct {
	Error string `json:"error"`
}

type server struct {
	agentURL      string
	agentPortFile string
	httpClient    *http.Client
}

func (s *server) resolveAgentURL() (string, error) {
	if s.agentURL != "" {
		return strings.TrimRight(s.agentURL, "/"), nil
	}
	if s.agentPortFile != "" {
		raw, err := os.ReadFile(s.agentPortFile)
		if err != nil {
			return "", err
		}
		port := strings.TrimSpace(string(raw))
		if port == "" {
			return "", errors.New("agent port file empty")
		}
		return "http://127.0.0.1:" + port, nil
	}
	return "", errors.New("neither AGENT_URL nor AGENT_PORT_FILE configured")
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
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

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	baseURL, err := s.resolveAgentURL()
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent starting"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent unavailable"})
		return
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent unavailable"})
		return
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent not ready"})
		return
	}

	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	var reqBody chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&reqBody); err != nil {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid JSON body"})
		return
	}

	msg := strings.TrimSpace(reqBody.Message)
	if msg == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}
	log.Printf("POST /chat message_len=%d", len(msg))

	baseURL, err := s.resolveAgentURL()
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent not ready"})
		return
	}

	payload, err := json.Marshal(chatRequest{Message: msg})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to encode request"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	agentReq, err := http.NewRequestWithContext(ctx, http.MethodPost, baseURL+"/chat", bytes.NewReader(payload))
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to create agent request"})
		return
	}
	agentReq.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(agentReq)
	if err != nil {
		log.Printf("agent request failed: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to reach support agent"})
		return
	}
	defer resp.Body.Close()

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to read agent response"})
		return
	}

	if resp.StatusCode != http.StatusOK {
		log.Printf("agent returned status %d: %s", resp.StatusCode, string(bodyBytes))
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: fmt.Sprintf("agent error (%d)", resp.StatusCode)})
		return
	}

	var agentResp chatResponse
	if err := json.Unmarshal(bodyBytes, &agentResp); err != nil {
		log.Printf("invalid agent response JSON: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "invalid agent response"})
		return
	}

	writeJSON(w, http.StatusOK, agentResp)
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	srv := &server{
		agentURL:      os.Getenv("AGENT_URL"),
		agentPortFile: os.Getenv("AGENT_PORT_FILE"),
		httpClient: &http.Client{
			Timeout: 120 * time.Second,
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("Kitebase Go backend listening on :%s", port)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(ctx)
}
