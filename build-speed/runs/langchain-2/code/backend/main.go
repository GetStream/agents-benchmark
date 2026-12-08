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
	Message string `json:"message"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type errorResponse struct {
	Error string `json:"error"`
}

func withCORS(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")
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
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	agentURL := strings.TrimRight(os.Getenv("AGENT_URL"), "/")
	if agentURL == "" {
		agentURL = "http://127.0.0.1:8001"
	}

	healthClient := &http.Client{Timeout: 3 * time.Second}
	chatClient := &http.Client{Timeout: 120 * time.Second}

	mux := http.NewServeMux()

	mux.HandleFunc("/health", withCORS(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
			return
		}
		req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, agentURL+"/health", nil)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent health request failed"})
			return
		}
		resp, err := healthClient.Do(req)
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent unavailable"})
			return
		}
		defer resp.Body.Close()
		_, _ = io.Copy(io.Discard, resp.Body)
		if resp.StatusCode != http.StatusOK {
			writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent not ready"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	}))

	mux.HandleFunc("/chat", withCORS(func(w http.ResponseWriter, r *http.Request) {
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

		upstreamReq, err := http.NewRequestWithContext(
			r.Context(),
			http.MethodPost,
			agentURL+"/chat",
			bytes.NewReader(encoded),
		)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: "failed to create upstream request"})
			return
		}
		upstreamReq.Header.Set("Content-Type", "application/json")

		upstreamResp, err := chatClient.Do(upstreamReq)
		if err != nil {
			log.Printf("agent request error: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to reach support agent"})
			return
		}
		defer upstreamResp.Body.Close()

		respBytes, err := io.ReadAll(io.LimitReader(upstreamResp.Body, 4<<20))
		if err != nil {
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to read agent response"})
			return
		}

		if upstreamResp.StatusCode != http.StatusOK {
			log.Printf("agent returned status %d: %s", upstreamResp.StatusCode, string(respBytes))
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "support agent returned an error"})
			return
		}

		var agentResp chatResponse
		if err := json.Unmarshal(respBytes, &agentResp); err != nil {
			log.Printf("failed to decode agent response: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "invalid agent response"})
			return
		}

		writeJSON(w, http.StatusOK, agentResp)
	}))

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("kitebase-backend listening on :%s (agent=%s)", port, agentURL)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
}
