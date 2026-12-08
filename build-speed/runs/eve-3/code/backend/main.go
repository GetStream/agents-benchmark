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

type eveSessionResp struct {
	OK         bool   `json:"ok"`
	SessionID  string `json:"sessionId"`
	DeliveryID string `json:"deliveryId"`
	Error      string `json:"error"`
	Code       string `json:"code"`
}

type streamLine struct {
	Eve      string          `json:"$eve"`
	At       string          `json:"at"`
	Facts    []streamFact    `json:"facts"`
	Progress json.RawMessage `json:"progress"`
}

type streamFact struct {
	Type  string          `json:"type"`
	Scope *factScope      `json:"scope"`
	Data  json.RawMessage `json:"data"`
}

type factScope struct {
	TurnID string `json:"turnId"`
	RunID  string `json:"runId"`
}

type turnStartedData struct {
	TurnID string `json:"turnId"`
	Cause  *struct {
		DeliveryID string `json:"deliveryId"`
	} `json:"cause"`
}

type deliveryConsumedData struct {
	DeliveryID string `json:"deliveryId"`
	TurnID     string `json:"turnId"`
}

type deliverySettledData struct {
	DeliveryID string `json:"deliveryId"`
	Outcome    string `json:"outcome"`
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
			Timeout: 0, // controlled by request context
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.handleHealth)
	mux.HandleFunc("OPTIONS /chat", s.handleCORS)
	mux.HandleFunc("POST /chat", s.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("Kitebase Go backend listening on :%s (eve=%s)", port, eveURL)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(shutdownCtx)
}

func setCORS(w http.ResponseWriter) {
	w.Header().Set("Access-Control-Allow-Origin", "*")
	w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-Session-Id, X-Keep-Session")
	w.Header().Set("Access-Control-Expose-Headers", "X-Session-Id")
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *server) handleCORS(w http.ResponseWriter, _ *http.Request) {
	setCORS(w)
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	setCORS(w)
	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "failed to build health request"})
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
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	setCORS(w)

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
	keepSession := incomingSessionID != "" || r.Header.Get("X-Keep-Session") == "1"

	var (
		sessionID  string
		deliveryID string
		err        error
	)

	if incomingSessionID != "" {
		deliveryID, err = s.sendFollowUp(ctx, incomingSessionID, msg)
		if err == nil {
			sessionID = incomingSessionID
		} else {
			log.Printf("follow-up on session %s failed (%v); creating fresh session", incomingSessionID, err)
		}
	}

	if sessionID == "" {
		sessionID, deliveryID, err = s.createSession(ctx, msg)
		if err != nil {
			log.Printf("create session failed: %v", err)
			writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to reach support agent"})
			return
		}
	}

	reply, err := s.waitForTurnReply(ctx, sessionID, deliveryID)
	if err != nil {
		log.Printf("wait for reply (session=%s delivery=%s) failed: %v", sessionID, deliveryID, err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "support agent failed to respond"})
		return
	}

	if keepSession {
		w.Header().Set("X-Session-Id", sessionID)
	} else {
		go s.endSession(sessionID)
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) createSession(ctx context.Context, message string) (string, string, error) {
	body, _ := json.Marshal(map[string]string{"message": message})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session", bytes.NewReader(body))
	if err != nil {
		return "", "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", "", err
	}
	defer resp.Body.Close()

	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if resp.StatusCode != http.StatusAccepted && resp.StatusCode != http.StatusOK {
		return "", "", fmt.Errorf("eve create session status %d: %s", resp.StatusCode, string(raw))
	}

	var parsed eveSessionResp
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", "", fmt.Errorf("parse create session response: %w", err)
	}
	if parsed.SessionID == "" {
		return "", "", fmt.Errorf("missing sessionId in response: %s", string(raw))
	}
	return parsed.SessionID, parsed.DeliveryID, nil
}

func (s *server) sendFollowUp(ctx context.Context, sessionID, message string) (string, error) {
	body, _ := json.Marshal(map[string]string{"message": message})
	endpoint := fmt.Sprintf("%s/eve/v1/session/%s", s.eveURL, url.PathEscape(sessionID))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if resp.StatusCode != http.StatusAccepted && resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("eve follow-up status %d: %s", resp.StatusCode, string(raw))
	}

	var parsed eveSessionResp
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", fmt.Errorf("parse follow-up response: %w", err)
	}
	return parsed.DeliveryID, nil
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

func (s *server) waitForTurnReply(ctx context.Context, sessionID, targetDeliveryID string) (string, error) {
	partsByID := make(map[string]string)
	replyPartsByTurn := make(map[string][]string)
	settledTurns := make(map[string]turnSettledData)
	targetTurnID := ""
	startIndex := 0

	for attempt := 0; attempt < 5; attempt++ {
		endpoint := fmt.Sprintf("%s/eve/v1/session/%s/stream?startIndex=%d", s.eveURL, url.PathEscape(sessionID), startIndex)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return "", err
		}
		resp, err := s.streamHTTP.Do(req)
		if err != nil {
			return "", err
		}

		if resp.StatusCode != http.StatusOK {
			raw, _ := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
			resp.Body.Close()
			return "", fmt.Errorf("stream returned HTTP %d: %s", resp.StatusCode, string(raw))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 64*1024), 8*1024*1024)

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

			if line.Eve != "" {
				if line.Eve == "stream.lease-ended" {
					leaseEnded = true
					break
				}
				if line.Eve == "stream.ended" {
					break
				}
				continue
			}

			// Stored line (event line or progress record) advances the stream cursor.
			startIndex++

			for _, fact := range line.Facts {
				switch fact.Type {
				case "turn.started":
					var d turnStartedData
					if json.Unmarshal(fact.Data, &d) == nil {
						if targetDeliveryID != "" && d.Cause != nil && d.Cause.DeliveryID == targetDeliveryID {
							targetTurnID = d.TurnID
						} else if targetDeliveryID == "" && targetTurnID == "" {
							targetTurnID = d.TurnID
						}
					}

				case "delivery.consumed":
					var d deliveryConsumedData
					if json.Unmarshal(fact.Data, &d) == nil {
						if targetDeliveryID != "" && d.DeliveryID == targetDeliveryID && d.TurnID != "" {
							targetTurnID = d.TurnID
						}
					}

				case "delivery.settled":
					var d deliverySettledData
					if json.Unmarshal(fact.Data, &d) == nil && targetDeliveryID != "" && d.DeliveryID == targetDeliveryID {
						if d.TurnID != "" {
							targetTurnID = d.TurnID
						}
						if d.Outcome != "handled" && d.Outcome != "" {
							resp.Body.Close()
							return "", fmt.Errorf("delivery %s ended with outcome %q", targetDeliveryID, d.Outcome)
						}
					}

				case "content.completed":
					var d contentCompletedData
					if json.Unmarshal(fact.Data, &d) == nil && d.Kind == "text" {
						partsByID[d.PartID] = d.Value
						if d.Phase == "reply" && fact.Scope != nil && fact.Scope.TurnID != "" {
							replyPartsByTurn[fact.Scope.TurnID] = append(replyPartsByTurn[fact.Scope.TurnID], d.PartID)
						}
					}

				case "turn.settled":
					var d turnSettledData
					if json.Unmarshal(fact.Data, &d) == nil {
						settledTurns[d.TurnID] = d
					}

				case "session.ended":
					var d sessionEndedData
					if json.Unmarshal(fact.Data, &d) == nil && d.Outcome == "failed" {
						resp.Body.Close()
						if d.Error != nil && d.Error.Message != "" {
							return "", fmt.Errorf("session failed: %s", d.Error.Message)
						}
						return "", errors.New("session failed")
					}
				}
			}

			if targetTurnID != "" {
				if settled, ok := settledTurns[targetTurnID]; ok {
					resp.Body.Close()
					if settled.Outcome != "completed" {
						if settled.Error != nil && settled.Error.Message != "" {
							return "", fmt.Errorf("turn %s %s: %s", targetTurnID, settled.Outcome, settled.Error.Message)
						}
						return "", fmt.Errorf("turn %s ended with outcome %q", targetTurnID, settled.Outcome)
					}
					replyIDs := settled.Reply
					if len(replyIDs) == 0 {
						replyIDs = replyPartsByTurn[targetTurnID]
					}
					var chunks []string
					for _, id := range replyIDs {
						if text, exists := partsByID[id]; exists && strings.TrimSpace(text) != "" {
							chunks = append(chunks, text)
						}
					}
					return strings.Join(chunks, "\n\n"), nil
				}
			}
		}

		scanErr := scanner.Err()
		resp.Body.Close()
		if leaseEnded {
			continue
		}
		if scanErr != nil {
			return "", fmt.Errorf("reading eve stream: %w", scanErr)
		}
		return "", errors.New("eve stream ended before turn settled")
	}

	return "", errors.New("exceeded stream lease reconnect attempts")
}
