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
	"strings"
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

type server struct {
	agentClient  *http.Client
	agentBaseURL string
}

func newAgentClient(socketPath string) (*http.Client, string) {
	if socketPath != "" {
		transport := &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var d net.Dialer
				return d.DialContext(ctx, "unix", socketPath)
			},
			MaxIdleConns:        32,
			IdleConnTimeout:     60 * time.Second,
			TLSHandshakeTimeout: 10 * time.Second,
		}
		return &http.Client{
			Transport: transport,
			Timeout:   120 * time.Second,
		}, "http://unix"
	}

	baseURL := strings.TrimRight(os.Getenv("AGENT_URL"), "/")
	if baseURL == "" {
		baseURL = "http://127.0.0.1:8001"
	}
	return &http.Client{
		Timeout: 120 * time.Second,
	}, baseURL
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
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.agentBaseURL+"/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent unavailable"})
		return
	}

	resp, err := s.agentClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent not ready"})
		return
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent unhealthy"})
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
	dec := json.NewDecoder(io.LimitReader(r.Body, 1<<20))
	if err := dec.Decode(&reqBody); err != nil {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid JSON body"})
		return
	}

	reqBody.Message = strings.TrimSpace(reqBody.Message)
	if reqBody.Message == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	encoded, err := json.Marshal(reqBody)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to encode request"})
		return
	}

	agentReq, err := http.NewRequestWithContext(
		r.Context(),
		http.MethodPost,
		s.agentBaseURL+"/chat",
		bytes.NewReader(encoded),
	)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to create agent request"})
		return
	}
	agentReq.Header.Set("Content-Type", "application/json")

	agentResp, err := s.agentClient.Do(agentReq)
	if err != nil {
		log.Printf("agent request failed: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "support agent unavailable"})
		return
	}
	defer agentResp.Body.Close()

	bodyBytes, err := io.ReadAll(io.LimitReader(agentResp.Body, 4<<20))
	if err != nil {
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to read agent response"})
		return
	}

	if agentResp.StatusCode != http.StatusOK {
		log.Printf("agent returned %d: %s", agentResp.StatusCode, string(bodyBytes))
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "support agent returned an error"})
		return
	}

	var parsed chatResponse
	if err := json.Unmarshal(bodyBytes, &parsed); err != nil || strings.TrimSpace(parsed.Reply) == "" {
		log.Printf("invalid agent response: %s", string(bodyBytes))
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "invalid response from support agent"})
		return
	}

	writeJSON(w, http.StatusOK, parsed)
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	agentSocket := os.Getenv("AGENT_SOCKET")
	client, baseURL := newAgentClient(agentSocket)
	srv := &server{
		agentClient:  client,
		agentBaseURL: baseURL,
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", withCORS(srv.handleHealth))
	mux.HandleFunc("/chat", withCORS(srv.handleChat))

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	log.Printf("Kitebase Go backend listening on :%s (agent=%s socket=%q)", port, baseURL, agentSocket)
	if err := httpServer.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("server error: %v", err)
	}
}
