package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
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
	Message        string `json:"message"`
	ConversationID string `json:"conversation_id,omitempty"`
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
	Scope json.RawMessage `json:"scope"`
	Data  json.RawMessage `json:"data"`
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
	Outcome    string `json:"outcome"`
	TurnID     string `json:"turnId"`
}

type sessionEndedData struct {
	Outcome string `json:"outcome"`
	Error   *struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

type convState struct {
	mu           sync.Mutex
	eveSessionID string
	nextIndex    int
	seenTurns    map[string]bool
}

type server struct {
	eveURL     string
	httpClient *http.Client
	streamHTTP *http.Client

	convMu sync.Mutex
	convs  map[string]*convState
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func (s *server) getOrCreateConv(id string) *convState {
	s.convMu.Lock()
	defer s.convMu.Unlock()
	cs, ok := s.convs[id]
	if !ok {
		cs = &convState{seenTurns: make(map[string]bool)}
		s.convs[id] = cs
	}
	return cs
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: err.Error()})
		return
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve server not reachable"})
		return
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: fmt.Sprintf("eve health status %d", resp.StatusCode)})
		return
	}
	if r.Method == http.MethodHead {
		w.WriteHeader(http.StatusOK)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}
	var req chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid JSON body"})
		return
	}
	msg := strings.TrimSpace(req.Message)
	if msg == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 180*time.Second)
	defer cancel()

	convID := strings.TrimSpace(req.ConversationID)
	var reply string
	var err error
	if convID == "" {
		reply, err = s.runOneShotTurn(ctx, msg)
	} else {
		reply, err = s.runConversationTurn(ctx, convID, msg)
	}
	if err != nil {
		log.Printf("chat error: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) createEveSession(ctx context.Context, message string) (string, string, error) {
	payload, err := json.Marshal(map[string]any{"message": message})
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

	bodyBytes, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", fmt.Errorf("create eve session status %d: %s", resp.StatusCode, strings.TrimSpace(string(bodyBytes)))
	}
	var sess eveSessionResp
	if err := json.Unmarshal(bodyBytes, &sess); err != nil {
		return "", "", fmt.Errorf("decode session response: %w", err)
	}
	if sess.SessionID == "" {
		sess.SessionID = resp.Header.Get("x-eve-session-id")
	}
	if sess.SessionID == "" {
		return "", "", fmt.Errorf("missing sessionId in eve response: %s", string(bodyBytes))
	}
	return sess.SessionID, sess.DeliveryID, nil
}

func (s *server) sendFollowUp(ctx context.Context, sessionID, message string) (string, error) {
	payload, err := json.Marshal(map[string]any{"message": message})
	if err != nil {
		return "", err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session/"+sessionID, bytes.NewReader(payload))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", fmt.Errorf("follow-up eve session: %w", err)
	}
	defer resp.Body.Close()

	bodyBytes, _ := io.ReadAll(resp.Body)
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", fmt.Errorf("follow-up status %d: %s", resp.StatusCode, strings.TrimSpace(string(bodyBytes)))
	}
	var res eveSessionResp
	if err := json.Unmarshal(bodyBytes, &res); err != nil {
		return "", fmt.Errorf("decode follow-up response: %w", err)
	}
	return res.DeliveryID, nil
}

func (s *server) runOneShotTurn(ctx context.Context, message string) (string, error) {
	sessionID, deliveryID, err := s.createEveSession(ctx, message)
	if err != nil {
		return "", err
	}
	defer s.endSessionAsync(sessionID)

	seenTurns := make(map[string]bool)
	reply, _, err := s.waitForTurn(ctx, sessionID, deliveryID, 0, seenTurns)
	return reply, err
}

func (s *server) runConversationTurn(ctx context.Context, convID, message string) (string, error) {
	cs := s.getOrCreateConv(convID)
	cs.mu.Lock()
	defer cs.mu.Unlock()

	var deliveryID string
	var err error
	if cs.eveSessionID == "" {
		cs.eveSessionID, deliveryID, err = s.createEveSession(ctx, message)
		if err != nil {
			return "", err
		}
		cs.nextIndex = 0
	} else {
		deliveryID, err = s.sendFollowUp(ctx, cs.eveSessionID, message)
		if err != nil {
			// If session expired/not active, transparently start a fresh one
			cs.eveSessionID, deliveryID, err = s.createEveSession(ctx, message)
			if err != nil {
				return "", err
			}
			cs.nextIndex = 0
			cs.seenTurns = make(map[string]bool)
		}
	}

	reply, newIndex, err := s.waitForTurn(ctx, cs.eveSessionID, deliveryID, cs.nextIndex, cs.seenTurns)
	cs.nextIndex = newIndex
	return reply, err
}

func (s *server) waitForTurn(ctx context.Context, sessionID, targetDeliveryID string, startIndex int, seenTurns map[string]bool) (string, int, error) {
	partText := make(map[string]string)
	var replyOrder []string
	var fallbackParts []string
	nextIndex := startIndex

	for {
		streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream?startIndex=%d", s.eveURL, sessionID, nextIndex)
		streamReq, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", nextIndex, err
		}
		streamResp, err := s.streamHTTP.Do(streamReq)
		if err != nil {
			return "", nextIndex, fmt.Errorf("open eve stream: %w", err)
		}
		if streamResp.StatusCode != http.StatusOK {
			errBody, _ := io.ReadAll(streamResp.Body)
			streamResp.Body.Close()
			return "", nextIndex, fmt.Errorf("eve stream status %d: %s", streamResp.StatusCode, strings.TrimSpace(string(errBody)))
		}

		reader := bufio.NewReaderSize(streamResp.Body, 64*1024)
		leaseEnded := false
		streamEnded := false
		var turnErr error
		turnDone := false

		for {
			lineBytes, readErr := reader.ReadBytes('\n')
			trimmed := bytes.TrimSpace(lineBytes)
			if len(trimmed) > 0 {
				var line eveStreamLine
				if err := json.Unmarshal(trimmed, &line); err != nil {
					log.Printf("stream parse warning: %v line=%s", err, string(trimmed))
				} else if line.Eve != "" {
					switch line.Eve {
					case "stream.lease-ended":
						leaseEnded = true
					case "stream.ended":
						streamEnded = true
					}
				} else {
					nextIndex++
					var lineTurnSettled *turnSettledData
					var lineTargetDeliverySettled bool

					for _, fact := range line.Facts {
						switch fact.Type {
						case "content.completed":
							var cc contentCompletedData
							if err := json.Unmarshal(fact.Data, &cc); err == nil {
								if cc.Kind == "text" {
									partText[cc.PartID] = cc.Value
									if cc.Phase == "reply" {
										fallbackParts = append(fallbackParts, cc.Value)
									}
								}
							}
						case "turn.settled":
							var ts turnSettledData
							if err := json.Unmarshal(fact.Data, &ts); err == nil {
								if !seenTurns[ts.TurnID] {
									seenTurns[ts.TurnID] = true
									tsCopy := ts
									lineTurnSettled = &tsCopy
								}
							}
						case "delivery.settled":
							var ds deliverySettledData
							if err := json.Unmarshal(fact.Data, &ds); err == nil {
								if targetDeliveryID != "" && ds.DeliveryID == targetDeliveryID {
									lineTargetDeliverySettled = true
								}
							}
						case "session.ended":
							var se sessionEndedData
							if err := json.Unmarshal(fact.Data, &se); err == nil && se.Outcome == "failed" {
								msg := "session failed"
								if se.Error != nil && se.Error.Message != "" {
									msg = fmt.Sprintf("%s: %s", se.Error.Code, se.Error.Message)
								}
								turnErr = fmt.Errorf("%s", msg)
								turnDone = true
							}
						}
					}

					if lineTurnSettled != nil && (targetDeliveryID == "" || lineTargetDeliverySettled) {
						if lineTurnSettled.Outcome == "completed" {
							replyOrder = lineTurnSettled.Reply
							turnDone = true
						} else {
							msg := lineTurnSettled.Outcome
							if lineTurnSettled.Error != nil && lineTurnSettled.Error.Message != "" {
								msg = fmt.Sprintf("%s: %s", lineTurnSettled.Error.Code, lineTurnSettled.Error.Message)
							}
							turnErr = fmt.Errorf("turn %s", msg)
							turnDone = true
						}
					} else if lineTurnSettled != nil {
						// Fallback in case delivery.settled wasn't in the same line
						if lineTurnSettled.Outcome == "completed" {
							replyOrder = lineTurnSettled.Reply
							turnDone = true
						} else {
							msg := lineTurnSettled.Outcome
							if lineTurnSettled.Error != nil && lineTurnSettled.Error.Message != "" {
								msg = fmt.Sprintf("%s: %s", lineTurnSettled.Error.Code, lineTurnSettled.Error.Message)
							}
							turnErr = fmt.Errorf("turn %s", msg)
							turnDone = true
						}
					}
				}
			}

			if turnDone || leaseEnded || streamEnded {
				break
			}
			if readErr != nil {
				if readErr == io.EOF {
					break
				}
				streamResp.Body.Close()
				return "", nextIndex, fmt.Errorf("read eve stream: %w", readErr)
			}
		}
		streamResp.Body.Close()

		if turnDone {
			if turnErr != nil {
				return "", nextIndex, turnErr
			}
			var out []string
			for _, id := range replyOrder {
				if txt, ok := partText[id]; ok && strings.TrimSpace(txt) != "" {
					out = append(out, txt)
				}
			}
			if len(out) == 0 {
				out = fallbackParts
			}
			return strings.TrimSpace(strings.Join(out, "\n\n")), nextIndex, nil
		}
		if streamEnded {
			if len(fallbackParts) > 0 {
				return strings.TrimSpace(strings.Join(fallbackParts, "\n\n")), nextIndex, nil
			}
			return "", nextIndex, fmt.Errorf("eve stream ended before turn settled")
		}
		if !leaseEnded {
			select {
			case <-ctx.Done():
				return "", nextIndex, ctx.Err()
			case <-time.After(150 * time.Millisecond):
			}
		}
	}
}

func (s *server) endSessionAsync(sessionID string) {
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session/"+sessionID+"/end", strings.NewReader(`{"reason":"completed"}`))
		if err != nil {
			return
		}
		req.Header.Set("Content-Type", "application/json")
		resp, err := s.httpClient.Do(req)
		if err != nil {
			return
		}
		_ = resp.Body.Close()
	}()
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	eveURL := strings.TrimRight(os.Getenv("EVE_URL"), "/")
	if eveURL == "" {
		eveURL = "http://127.0.0.1:2000"
	}

	srv := &server{
		eveURL:     eveURL,
		httpClient: &http.Client{Timeout: 30 * time.Second},
		streamHTTP: &http.Client{Timeout: 0},
		convs:      make(map[string]*convState),
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", withCORS(srv.handleHealth))
	mux.HandleFunc("/chat", withCORS(srv.handleChat))

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 15 * time.Second,
	}

	log.Printf("Kitebase Go backend listening on :%s (eve=%s)", port, eveURL)
	if err := httpServer.ListenAndServe(); err != nil {
		log.Fatalf("server error: %v", err)
	}
}
