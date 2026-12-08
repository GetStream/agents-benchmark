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
	"strings"
	"sync"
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
	Eve      string          `json:"$eve"`
	At       string          `json:"at"`
	Facts    []eveFact       `json:"facts"`
	Progress json.RawMessage `json:"progress"`
}

type eveFact struct {
	Type  string          `json:"type"`
	Scope eveScope        `json:"scope"`
	Data  json.RawMessage `json:"data"`
}

type eveScope struct {
	TurnID string `json:"turnId"`
	RunID  string `json:"runId"`
}

type turnStartedData struct {
	TurnID string `json:"turnId"`
	Cause  struct {
		DeliveryID string `json:"deliveryId"`
	} `json:"cause"`
}

type deliveryConsumedData struct {
	DeliveryID string `json:"deliveryId"`
	TurnID     string `json:"turnId"`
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

type deliverySettledData struct {
	DeliveryID string `json:"deliveryId"`
	TurnID     string `json:"turnId"`
	Outcome    string `json:"outcome"`
}

type clientSession struct {
	mu           sync.Mutex
	eveSessionID string
}

type server struct {
	eveURL     string
	httpClient *http.Client
	streamHTTP *http.Client

	sessionsMu sync.Mutex
	sessions   map[string]*clientSession
}

func newServer(eveURL string) *server {
	return &server{
		eveURL: strings.TrimRight(eveURL, "/"),
		httpClient: &http.Client{
			Timeout: 30 * time.Second,
		},
		streamHTTP: &http.Client{
			// No total client timeout; controlled via request context.
			Timeout: 0,
		},
		sessions: make(map[string]*clientSession),
	}
}

func (s *server) getOrCreateClientSession(id string) *clientSession {
	s.sessionsMu.Lock()
	defer s.sessionsMu.Unlock()
	cs, ok := s.sessions[id]
	if !ok {
		cs = &clientSession{}
		s.sessions[id] = cs
	}
	return cs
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
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false})
		return
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false})
		return
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"ok": false})
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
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

	clientSessionID := strings.TrimSpace(r.Header.Get("X-Session-Id"))

	var (
		reply string
		err   error
	)

	if clientSessionID == "" {
		reply, err = s.runStatelessTurn(ctx, msg)
	} else {
		reply, err = s.runSessionTurn(ctx, clientSessionID, msg)
		w.Header().Set("X-Session-Id", clientSessionID)
	}

	if err != nil {
		log.Printf("chat error: %v", err)
		writeJSON(w, http.StatusInternalServerError, errorResponse{Error: err.Error()})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) runStatelessTurn(ctx context.Context, message string) (string, error) {
	sessionID, deliveryID, err := s.createEveSession(ctx, message)
	if err != nil {
		return "", err
	}
	defer func() {
		go s.endEveSession(sessionID)
	}()

	return s.waitForTurnReply(ctx, sessionID, deliveryID)
}

func (s *server) runSessionTurn(ctx context.Context, clientSessionID, message string) (string, error) {
	cs := s.getOrCreateClientSession(clientSessionID)
	cs.mu.Lock()
	defer cs.mu.Unlock()

	if cs.eveSessionID != "" {
		deliveryID, status, err := s.sendEveFollowUp(ctx, cs.eveSessionID, message)
		if err == nil {
			return s.waitForTurnReply(ctx, cs.eveSessionID, deliveryID)
		}
		// If the session is no longer active, create a new one.
		if status != http.StatusConflict && status != http.StatusNotFound {
			return "", err
		}
		cs.eveSessionID = ""
	}

	sessionID, deliveryID, err := s.createEveSession(ctx, message)
	if err != nil {
		return "", err
	}
	cs.eveSessionID = sessionID
	return s.waitForTurnReply(ctx, sessionID, deliveryID)
}

func (s *server) createEveSession(ctx context.Context, message string) (string, string, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", "", err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session", bytes.NewReader(payload))
	if err != nil {
		return "", "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", "", fmt.Errorf("create eve session: %w", err)
	}
	defer resp.Body.Close()

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", "", fmt.Errorf("read create session response: %w", err)
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", fmt.Errorf("eve create session HTTP %d: %s", resp.StatusCode, strings.TrimSpace(string(bodyBytes)))
	}

	var parsed eveSessionResp
	if err := json.Unmarshal(bodyBytes, &parsed); err != nil {
		return "", "", fmt.Errorf("parse create session response: %w", err)
	}
	if parsed.SessionID == "" || parsed.DeliveryID == "" {
		return "", "", fmt.Errorf("eve create session missing sessionId/deliveryId: %s", string(bodyBytes))
	}

	return parsed.SessionID, parsed.DeliveryID, nil
}

func (s *server) sendEveFollowUp(ctx context.Context, sessionID, message string) (string, int, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", 0, err
	}

	url := fmt.Sprintf("%s/eve/v1/session/%s", s.eveURL, sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(payload))
	if err != nil {
		return "", 0, err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", 0, fmt.Errorf("send eve follow-up: %w", err)
	}
	defer resp.Body.Close()

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", resp.StatusCode, fmt.Errorf("read follow-up response: %w", err)
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", resp.StatusCode, fmt.Errorf("eve follow-up HTTP %d: %s", resp.StatusCode, strings.TrimSpace(string(bodyBytes)))
	}

	var parsed eveSessionResp
	if err := json.Unmarshal(bodyBytes, &parsed); err != nil {
		return "", resp.StatusCode, fmt.Errorf("parse follow-up response: %w", err)
	}
	if parsed.DeliveryID == "" {
		return "", resp.StatusCode, fmt.Errorf("eve follow-up missing deliveryId: %s", string(bodyBytes))
	}

	return parsed.DeliveryID, resp.StatusCode, nil
}

func (s *server) endEveSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	url := fmt.Sprintf("%s/eve/v1/session/%s/end", s.eveURL, sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader([]byte(`{}`)))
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

func (s *server) waitForTurnReply(ctx context.Context, sessionID, deliveryID string) (string, error) {
	startIndex := 0
	targetTurnID := ""
	partsByID := make(map[string]string)
	replyPartsByTurn := make(map[string][]string)

	for {
		if ctx.Err() != nil {
			return "", ctx.Err()
		}

		streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream?startIndex=%d", s.eveURL, sessionID, startIndex)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}

		resp, err := s.streamHTTP.Do(req)
		if err != nil {
			return "", fmt.Errorf("open eve stream: %w", err)
		}

		if resp.StatusCode != http.StatusOK {
			body, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
			resp.Body.Close()
			return "", fmt.Errorf("eve stream HTTP %d: %s", resp.StatusCode, strings.TrimSpace(string(body)))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 0, 64*1024), 10*1024*1024)

		leaseEnded := false
		streamEnded := false

		for scanner.Scan() {
			raw := strings.TrimSpace(scanner.Text())
			if raw == "" {
				continue
			}

			var line eveStreamLine
			if err := json.Unmarshal([]byte(raw), &line); err != nil {
				continue
			}

			if line.Eve != "" {
				switch line.Eve {
				case "stream.lease-ended":
					leaseEnded = true
				case "stream.ended":
					streamEnded = true
				}
				if leaseEnded || streamEnded {
					break
				}
				continue
			}

			// Stored line (event line or progress record) advances the cursor.
			startIndex++

			for _, fact := range line.Facts {
				switch fact.Type {
				case "turn.started":
					var d turnStartedData
					if json.Unmarshal(fact.Data, &d) == nil {
						if d.Cause.DeliveryID == deliveryID && d.TurnID != "" {
							targetTurnID = d.TurnID
						}
					}
				case "delivery.consumed":
					var d deliveryConsumedData
					if json.Unmarshal(fact.Data, &d) == nil {
						if d.DeliveryID == deliveryID && d.TurnID != "" {
							targetTurnID = d.TurnID
						}
					}
				case "content.completed":
					var d contentCompletedData
					if json.Unmarshal(fact.Data, &d) == nil && d.Kind == "text" {
						partsByID[d.PartID] = d.Value
						if d.Phase == "reply" && fact.Scope.TurnID != "" {
							replyPartsByTurn[fact.Scope.TurnID] = append(replyPartsByTurn[fact.Scope.TurnID], d.PartID)
						}
					}
				case "delivery.settled":
					var d deliverySettledData
					if json.Unmarshal(fact.Data, &d) == nil && d.DeliveryID == deliveryID {
						if d.TurnID != "" && targetTurnID == "" {
							targetTurnID = d.TurnID
						}
					}
				case "turn.settled":
					var d turnSettledData
					if json.Unmarshal(fact.Data, &d) == nil {
						turnID := d.TurnID
						if turnID == "" {
							turnID = fact.Scope.TurnID
						}
						if targetTurnID != "" && turnID == targetTurnID {
							resp.Body.Close()
							if d.Outcome != "completed" {
								msg := fmt.Sprintf("agent turn %s ended with outcome %s", turnID, d.Outcome)
								if d.Error != nil && d.Error.Message != "" {
									msg = fmt.Sprintf("%s: %s", msg, d.Error.Message)
								}
								return "", errors.New(msg)
							}
							partIDs := d.Reply
							if len(partIDs) == 0 {
								partIDs = replyPartsByTurn[turnID]
							}
							var chunks []string
							for _, pid := range partIDs {
								if text, ok := partsByID[pid]; ok && strings.TrimSpace(text) != "" {
									chunks = append(chunks, text)
								}
							}
							return strings.TrimSpace(strings.Join(chunks, "\n\n")), nil
						}
					}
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
			if ctx.Err() != nil {
				return "", ctx.Err()
			}
			// Reconnect from startIndex on transient stream EOF/reset.
			time.Sleep(150 * time.Millisecond)
			continue
		}
		// Clean EOF before turn settled; reconnect from current startIndex.
		time.Sleep(150 * time.Millisecond)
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	eveURL := os.Getenv("EVE_URL")
	if eveURL == "" {
		eveURL = "http://127.0.0.1:3001"
	}

	srv := newServer(eveURL)
	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	addr := ":" + port
	httpSrv := &http.Server{
		Addr:              addr,
		Handler:           withCORS(mux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("kitebase-backend listening on %s (eve=%s)", addr, eveURL)
	if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server failed: %v", err)
	}
}
