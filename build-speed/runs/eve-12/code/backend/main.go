package main

import (
	"bufio"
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

type eveSessionResp struct {
	OK         bool   `json:"ok"`
	SessionID  string `json:"sessionId"`
	DeliveryID string `json:"deliveryId"`
	Code       string `json:"code"`
	Error      string `json:"error"`
}

type eveStreamLine struct {
	Eve   string     `json:"$eve"`
	Facts []eveFact  `json:"facts"`
}

type eveFact struct {
	Type  string          `json:"type"`
	Scope eveScope        `json:"scope"`
	Data  json.RawMessage `json:"data"`
}

type eveScope struct {
	TurnID string `json:"turnId"`
}

type contentCompletedData struct {
	PartID string `json:"partId"`
	Kind   string `json:"kind"`
	Phase  string `json:"phase"`
	Value  string `json:"value"`
}

type deliveryEventData struct {
	DeliveryID string `json:"deliveryId"`
	TurnID     string `json:"turnId"`
	Outcome    string `json:"outcome"`
}

type turnSettledData struct {
	TurnID  string   `json:"turnId"`
	Outcome string   `json:"outcome"`
	Reply   []string `json:"reply"`
	Error   any      `json:"error"`
}

type server struct {
	eveURL     string
	httpClient *http.Client
	healthHTTP *http.Client
}

func newServer(eveURL string) *server {
	return &server{
		eveURL: strings.TrimRight(eveURL, "/"),
		httpClient: &http.Client{
			Timeout: 0, // per-request context controls timeout
		},
		healthHTTP: &http.Client{
			Timeout: 2 * time.Second,
		},
	}
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-Session-Id")
		w.Header().Set("Access-Control-Expose-Headers", "X-Session-Id")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve health check error"})
		return
	}
	resp, err := s.healthHTTP.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve runtime not ready"})
		return
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: fmt.Sprintf("eve health returned %d", resp.StatusCode)})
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

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	incomingSessionID := strings.TrimSpace(r.Header.Get("X-Session-Id"))
	stateless := incomingSessionID == ""
	existingSessionID := incomingSessionID
	if existingSessionID == "new" {
		existingSessionID = ""
	}

	sessionID, deliveryID, isFirstTurn, err := s.sendMessage(ctx, existingSessionID, msg)
	if err != nil {
		log.Printf("error sending message to eve: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to reach support agent"})
		return
	}

	reply, err := s.waitForReply(ctx, sessionID, deliveryID, isFirstTurn)
	if err != nil {
		log.Printf("error waiting for eve reply (session=%s): %v", sessionID, err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to get reply from support agent"})
		return
	}

	if stateless {
		go s.endSession(sessionID)
	} else {
		w.Header().Set("X-Session-Id", sessionID)
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) sendMessage(ctx context.Context, existingSessionID, message string) (string, string, bool, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", "", false, err
	}

	// If caller provided an existing session ID, try continuing it first.
	if existingSessionID != "" {
		url := fmt.Sprintf("%s/eve/v1/session/%s", s.eveURL, existingSessionID)
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(payload))
		if err != nil {
			return "", "", false, err
		}
		req.Header.Set("Content-Type", "application/json")
		resp, err := s.httpClient.Do(req)
		if err != nil {
			return "", "", false, err
		}
		body, _ := io.ReadAll(resp.Body)
		resp.Body.Close()

		if resp.StatusCode >= 200 && resp.StatusCode < 300 {
			var parsed eveSessionResp
			if err := json.Unmarshal(body, &parsed); err != nil {
				return "", "", false, err
			}
			sid := parsed.SessionID
			if sid == "" {
				sid = existingSessionID
			}
			return sid, parsed.DeliveryID, false, nil
		}
		// If the session is no longer active (409/404), fall through to creating a fresh session.
		if resp.StatusCode != http.StatusConflict && resp.StatusCode != http.StatusNotFound {
			return "", "", false, fmt.Errorf("eve continue session returned %d: %s", resp.StatusCode, string(body))
		}
	}

	// Create a new session with the message.
	url := fmt.Sprintf("%s/eve/v1/session", s.eveURL)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(payload))
	if err != nil {
		return "", "", false, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", "", false, err
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", false, fmt.Errorf("eve create session returned %d: %s", resp.StatusCode, string(body))
	}

	var parsed eveSessionResp
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", "", false, err
	}
	if parsed.SessionID == "" {
		return "", "", false, errors.New("eve returned empty sessionId")
	}
	return parsed.SessionID, parsed.DeliveryID, true, nil
}

func (s *server) waitForReply(ctx context.Context, sessionID, targetDeliveryID string, isFirstTurn bool) (string, error) {
	partsByID := make(map[string]contentCompletedData)
	settledTurns := make(map[string]turnSettledData)
	targetTurnID := ""
	if isFirstTurn {
		targetTurnID = "turn_0"
	}

	startIndex := 0
	for {
		streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream", s.eveURL, sessionID)
		if startIndex > 0 {
			streamURL = fmt.Sprintf("%s?startIndex=%d", streamURL, startIndex)
		}

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}
		resp, err := s.httpClient.Do(req)
		if err != nil {
			return "", err
		}
		if resp.StatusCode != http.StatusOK {
			body, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			return "", fmt.Errorf("eve stream returned %d: %s", resp.StatusCode, string(body))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 64*1024), 4*1024*1024)

		leaseEnded := false
		streamEnded := false

		for scanner.Scan() {
			lineBytes := bytes.TrimSpace(scanner.Bytes())
			if len(lineBytes) == 0 {
				continue
			}

			var line eveStreamLine
			if err := json.Unmarshal(lineBytes, &line); err != nil {
				continue
			}

			if line.Eve != "" {
				if line.Eve == "stream.lease-ended" {
					leaseEnded = true
					break
				}
				if line.Eve == "stream.ended" {
					streamEnded = true
					break
				}
				continue
			}

			// Stored line (either facts or progress) advances stream cursor
			startIndex++

			for _, fact := range line.Facts {
				switch fact.Type {
				case "content.completed":
					var d contentCompletedData
					if err := json.Unmarshal(fact.Data, &d); err == nil && d.Kind == "text" {
						partsByID[d.PartID] = d
					}
				case "delivery.consumed", "delivery.settled":
					var d deliveryEventData
					if err := json.Unmarshal(fact.Data, &d); err == nil && targetDeliveryID != "" && d.DeliveryID == targetDeliveryID {
						if d.TurnID != "" {
							targetTurnID = d.TurnID
						} else if fact.Scope.TurnID != "" {
							targetTurnID = fact.Scope.TurnID
						}
					}
				case "turn.settled":
					var d turnSettledData
					if err := json.Unmarshal(fact.Data, &d); err == nil {
						tid := d.TurnID
						if tid == "" {
							tid = fact.Scope.TurnID
						}
						if tid != "" {
							settledTurns[tid] = d
							if targetTurnID == "" && isFirstTurn {
								targetTurnID = tid
							}
						}
					}
				}
			}

			if targetTurnID != "" {
				if settled, ok := settledTurns[targetTurnID]; ok {
					resp.Body.Close()
					if settled.Outcome != "completed" {
						return "", fmt.Errorf("turn %s ended with outcome %s: %v", targetTurnID, settled.Outcome, settled.Error)
					}
					var replyParts []string
					for _, pid := range settled.Reply {
						if p, exists := partsByID[pid]; exists && p.Value != "" {
							replyParts = append(replyParts, p.Value)
						}
					}
					return strings.TrimSpace(strings.Join(replyParts, "\n\n")), nil
				}
			}
		}

		scanErr := scanner.Err()
		resp.Body.Close()

		if leaseEnded {
			continue
		}
		if streamEnded {
			return "", errors.New("eve session stream ended before turn settled")
		}
		if scanErr != nil {
			return "", scanErr
		}
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		// Unexpected EOF without stream.ended; wait briefly and reconnect.
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(100 * time.Millisecond):
		}
	}
}

func (s *server) endSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	url := fmt.Sprintf("%s/eve/v1/session/%s/end", s.eveURL, sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, nil)
	if err != nil {
		return
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		return
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	resp.Body.Close()
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	eveURL := os.Getenv("EVE_URL")
	if eveURL == "" {
		eveURL = "http://127.0.0.1:2000"
	}

	srv := newServer(eveURL)
	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("Go backend listening on :%s (eve=%s)", port, eveURL)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	<-sigCh

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(ctx)
}
