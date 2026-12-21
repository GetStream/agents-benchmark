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
	"net/url"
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

type createSessionResponse struct {
	OK        bool   `json:"ok"`
	SessionID string `json:"sessionId"`
	Error     string `json:"error"`
}

type streamLine struct {
	Eve   string       `json:"$eve"`
	At    string       `json:"at"`
	Facts []streamFact `json:"facts"`
}

type streamFact struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

type contentCompletedData struct {
	PartID string `json:"partId"`
	Kind   string `json:"kind"`
	Phase  string `json:"phase"`
	Value  string `json:"value"`
}

type turnSettledData struct {
	TurnID  string   `json:"turnId"`
	Outcome string   `json:"outcome"`
	Reply   []string `json:"reply"`
	Error   *struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

type sessionEndedData struct {
	Outcome string `json:"outcome"`
	Error   *struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

type server struct {
	eveURL     string
	httpClient *http.Client
	streamHTTP *http.Client
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "invalid eve health url"})
		return
	}

	resp, err := s.httpClient.Do(req)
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

	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "status": "ready"})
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

	message := strings.TrimSpace(reqBody.Message)
	if message == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	sessionID, err := s.createSession(ctx, message)
	if err != nil {
		log.Printf("createSession failed: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: err.Error()})
		return
	}

	defer func() {
		go s.endSession(sessionID)
	}()

	reply, err := s.waitForReply(ctx, sessionID)
	if err != nil {
		log.Printf("waitForReply(%s) failed: %v", sessionID, err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: err.Error()})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) createSession(ctx context.Context, message string) (string, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session", bytes.NewReader(payload))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", fmt.Errorf("failed to call eve session endpoint: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", err
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", fmt.Errorf("eve session create returned %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
	}

	var parsed createSessionResponse
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", fmt.Errorf("invalid session response: %w", err)
	}
	if parsed.SessionID == "" {
		return "", errors.New("eve returned empty sessionId")
	}
	return parsed.SessionID, nil
}

func (s *server) waitForReply(ctx context.Context, sessionID string) (string, error) {
	partsByID := make(map[string]string)
	replyPhaseOrder := make([]string, 0, 4)
	seenReplyPhase := make(map[string]bool)

	for attempt := 0; attempt < 5; attempt++ {
		streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream", s.eveURL, url.PathEscape(sessionID))
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}
		req.Header.Set("Accept", "application/x-ndjson, application/json")

		resp, err := s.streamHTTP.Do(req)
		if err != nil {
			return "", fmt.Errorf("failed to connect to eve stream: %w", err)
		}

		if resp.StatusCode != http.StatusOK {
			body, _ := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
			resp.Body.Close()
			return "", fmt.Errorf("eve stream returned %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 64*1024), 4*1024*1024)

		leaseEnded := false
		for scanner.Scan() {
			rawLine := strings.TrimSpace(scanner.Text())
			if rawLine == "" {
				continue
			}

			var line streamLine
			if err := json.Unmarshal([]byte(rawLine), &line); err != nil {
				continue
			}

			if line.Eve == "stream.lease-ended" {
				leaseEnded = true
				break
			}
			if line.Eve == "stream.ended" {
				break
			}

			for _, fact := range line.Facts {
				switch fact.Type {
				case "content.completed":
					var d contentCompletedData
					if err := json.Unmarshal(fact.Data, &d); err == nil && d.Kind == "text" {
						partsByID[d.PartID] = d.Value
						if d.Phase == "reply" && !seenReplyPhase[d.PartID] {
							seenReplyPhase[d.PartID] = true
							replyPhaseOrder = append(replyPhaseOrder, d.PartID)
						}
					}
				case "turn.settled":
					var d turnSettledData
					if err := json.Unmarshal(fact.Data, &d); err == nil {
						resp.Body.Close()
						if d.Outcome != "completed" {
							msg := d.Outcome
							if d.Error != nil && d.Error.Message != "" {
								msg = d.Error.Message
							}
							return "", fmt.Errorf("turn %s: %s", d.Outcome, msg)
						}
						reply := assembleReply(d.Reply, replyPhaseOrder, partsByID)
						return reply, nil
					}
				case "session.ended":
					var d sessionEndedData
					if err := json.Unmarshal(fact.Data, &d); err == nil {
						resp.Body.Close()
						if reply := assembleReply(nil, replyPhaseOrder, partsByID); reply != "" && d.Outcome == "completed" {
							return reply, nil
						}
						msg := d.Outcome
						if d.Error != nil && d.Error.Message != "" {
							msg = d.Error.Message
						}
						return "", fmt.Errorf("session ended before turn settled (%s): %s", d.Outcome, msg)
					}
				}
			}
		}

		scanErr := scanner.Err()
		resp.Body.Close()

		if leaseEnded {
			continue
		}
		if scanErr != nil {
			return "", fmt.Errorf("error reading eve stream: %w", scanErr)
		}
		break
	}

	if reply := assembleReply(nil, replyPhaseOrder, partsByID); reply != "" {
		return reply, nil
	}
	return "", errors.New("eve stream ended without a completed reply")
}

func assembleReply(replyIDs []string, fallbackIDs []string, parts map[string]string) string {
	ids := replyIDs
	if len(ids) == 0 {
		ids = fallbackIDs
	}
	chunks := make([]string, 0, len(ids))
	for _, id := range ids {
		if text, ok := parts[id]; ok && strings.TrimSpace(text) != "" {
			chunks = append(chunks, strings.TrimSpace(text))
		}
	}
	return strings.Join(chunks, "\n\n")
}

func (s *server) endSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	endpoint := fmt.Sprintf("%s/eve/v1/session/%s/end", s.eveURL, url.PathEscape(sessionID))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader([]byte("{}")))
	if err != nil {
		return
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := s.httpClient.Do(req)
	if err != nil {
		return
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Accept")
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

func main() {
	port := strings.TrimSpace(os.Getenv("PORT"))
	if port == "" {
		port = "8080"
	}
	eveURL := strings.TrimRight(strings.TrimSpace(os.Getenv("EVE_URL")), "/")
	if eveURL == "" {
		eveURL = "http://127.0.0.1:3000"
	}

	s := &server{
		eveURL: eveURL,
		httpClient: &http.Client{
			Timeout: 30 * time.Second,
		},
		streamHTTP: &http.Client{
			Timeout: 0,
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", s.handleHealth)
	mux.HandleFunc("/chat", s.handleChat)

	httpServer := &http.Server{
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
		_ = httpServer.Shutdown(ctx)
	}()

	log.Printf("Go backend listening on :%s (EVE_URL=%s)", port, eveURL)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}
