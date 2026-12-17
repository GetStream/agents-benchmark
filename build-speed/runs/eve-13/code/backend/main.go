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
	Message   string `json:"message"`
	SessionID string `json:"session_id,omitempty"`
}

type chatResponse struct {
	Reply string `json:"reply"`
}

type eveCreateResponse struct {
	OK         bool   `json:"ok"`
	SessionID  string `json:"sessionId"`
	DeliveryID string `json:"deliveryId"`
	Error      string `json:"error"`
	Code       string `json:"code"`
}

type eveSendResponse struct {
	OK         bool   `json:"ok"`
	DeliveryID string `json:"deliveryId"`
	Error      string `json:"error"`
	Code       string `json:"code"`
}

type streamEnvelope struct {
	Eve   string       `json:"$eve,omitempty"`
	Facts []streamFact `json:"facts,omitempty"`
}

type streamFact struct {
	Type  string          `json:"type"`
	Scope *factScope      `json:"scope,omitempty"`
	Data  json.RawMessage `json:"data"`
}

type factScope struct {
	TurnID string `json:"turnId,omitempty"`
	RunID  string `json:"runId,omitempty"`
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
	Error   any      `json:"error,omitempty"`
}

type deliveryData struct {
	DeliveryID string `json:"deliveryId"`
	TurnID     string `json:"turnId,omitempty"`
	Outcome    string `json:"outcome,omitempty"`
}

type sessionEndedData struct {
	Outcome string `json:"outcome"`
	Error   any    `json:"error,omitempty"`
}

type server struct {
	eveURL     string
	httpClient *http.Client
}

func (s *server) setCORS(w http.ResponseWriter) {
	w.Header().Set("Access-Control-Allow-Origin", "*")
	w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-Session-Id, X-Keep-Session")
	w.Header().Set("Access-Control-Expose-Headers", "X-Session-Id")
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	s.setCORS(w)
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		http.Error(w, `{"status":"error"}`, http.StatusServiceUnavailable)
		return
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusServiceUnavailable)
		_, _ = w.Write([]byte(`{"status":"starting"}`))
		return
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)

	if resp.StatusCode != http.StatusOK {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusServiceUnavailable)
		_, _ = w.Write([]byte(`{"status":"starting"}`))
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	if r.Method == http.MethodGet {
		_, _ = w.Write([]byte(`{"status":"ok"}`))
	}
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	s.setCORS(w)
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	var reqBody chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&reqBody); err != nil {
		writeJSONError(w, http.StatusBadRequest, "invalid JSON body")
		return
	}

	msg := strings.TrimSpace(reqBody.Message)
	if msg == "" {
		writeJSONError(w, http.StatusBadRequest, "message is required")
		return
	}

	sessionID := strings.TrimSpace(reqBody.SessionID)
	if sessionID == "" {
		sessionID = strings.TrimSpace(r.Header.Get("X-Session-Id"))
	}
	keepSession := r.Header.Get("X-Keep-Session") == "1" || sessionID != ""

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	var deliveryID string
	var err error

	if sessionID != "" {
		deliveryID, err = s.sendFollowUp(ctx, sessionID, msg)
		if errors.Is(err, errSessionNotActive) {
			sessionID = ""
		} else if err != nil {
			log.Printf("follow-up error (session=%s): %v", sessionID, err)
			writeJSONError(w, http.StatusBadGateway, "failed to send message to agent")
			return
		}
	}

	if sessionID == "" {
		sessionID, deliveryID, err = s.createSession(ctx, msg)
		if err != nil {
			log.Printf("create session error: %v", err)
			writeJSONError(w, http.StatusBadGateway, "failed to start agent session")
			return
		}
	}

	reply, err := s.waitForReply(ctx, sessionID, deliveryID)
	if err != nil {
		log.Printf("stream reply error (session=%s, delivery=%s): %v", sessionID, deliveryID, err)
		writeJSONError(w, http.StatusBadGateway, "failed to get reply from agent")
		return
	}

	if !keepSession {
		go s.endSession(sessionID)
	} else {
		w.Header().Set("X-Session-Id", sessionID)
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(chatResponse{Reply: reply})
}

var errSessionNotActive = errors.New("session not active")

func (s *server) createSession(ctx context.Context, message string) (string, string, error) {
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
		return "", "", err
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", "", err
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", fmt.Errorf("eve create session status %d: %s", resp.StatusCode, string(body))
	}

	var parsed eveCreateResponse
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", "", err
	}
	if parsed.SessionID == "" {
		return "", "", fmt.Errorf("empty sessionId from eve: %s", string(body))
	}
	return parsed.SessionID, parsed.DeliveryID, nil
}

func (s *server) sendFollowUp(ctx context.Context, sessionID, message string) (string, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", err
	}

	endpoint := s.eveURL + "/eve/v1/session/" + url.PathEscape(sessionID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(payload))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", err
	}

	if resp.StatusCode == http.StatusConflict || resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusGone {
		return "", errSessionNotActive
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", fmt.Errorf("eve follow-up status %d: %s", resp.StatusCode, string(body))
	}

	var parsed eveSendResponse
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", err
	}
	return parsed.DeliveryID, nil
}

func (s *server) endSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	endpoint := s.eveURL + "/eve/v1/session/" + url.PathEscape(sessionID) + "/end"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader([]byte(`{}`)))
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

func (s *server) waitForReply(ctx context.Context, sessionID, targetDeliveryID string) (string, error) {
	partsByID := make(map[string]contentCompletedData)
	replyPartsByTurn := make(map[string][]string)
	turnSettled := make(map[string]turnSettledData)
	deliveryTurn := ""
	startIndex := 0

	for {
		streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream", s.eveURL, url.PathEscape(sessionID))
		if startIndex > 0 {
			streamURL = fmt.Sprintf("%s?startIndex=%d", streamURL, startIndex)
		}

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}
		req.Header.Set("Accept", "application/x-ndjson")

		resp, err := s.httpClient.Do(req)
		if err != nil {
			return "", err
		}

		if resp.StatusCode != http.StatusOK {
			body, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
			resp.Body.Close()
			return "", fmt.Errorf("eve stream status %d: %s", resp.StatusCode, string(body))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 0, 64*1024), 8*1024*1024)

		leaseEnded := false
		for scanner.Scan() {
			line := strings.TrimSpace(scanner.Text())
			if line == "" {
				continue
			}
			var env streamEnvelope
			if err := json.Unmarshal([]byte(line), &env); err != nil {
				continue
			}

			if env.Eve != "" {
				if env.Eve == "stream.lease-ended" {
					leaseEnded = true
					break
				}
				if env.Eve == "stream.ended" {
					resp.Body.Close()
					return "", errors.New("session stream ended before reply settled")
				}
				continue
			}

			// Stored line (event line or progress record) advances line cursor
			startIndex++

			var settledDelivery *deliveryData
			for _, fact := range env.Facts {
				switch fact.Type {
				case "content.completed":
					var cd contentCompletedData
					if err := json.Unmarshal(fact.Data, &cd); err == nil {
						partsByID[cd.PartID] = cd
						if cd.Kind == "text" && cd.Phase == "reply" && fact.Scope != nil && fact.Scope.TurnID != "" {
							replyPartsByTurn[fact.Scope.TurnID] = append(replyPartsByTurn[fact.Scope.TurnID], cd.Value)
						}
					}
				case "delivery.consumed":
					var dd deliveryData
					if err := json.Unmarshal(fact.Data, &dd); err == nil {
						if targetDeliveryID != "" && dd.DeliveryID == targetDeliveryID {
							if dd.TurnID != "" {
								deliveryTurn = dd.TurnID
							} else if fact.Scope != nil && fact.Scope.TurnID != "" {
								deliveryTurn = fact.Scope.TurnID
							}
						}
					}
				case "turn.settled":
					var td turnSettledData
					if err := json.Unmarshal(fact.Data, &td); err == nil {
						tid := td.TurnID
						if tid == "" && fact.Scope != nil {
							tid = fact.Scope.TurnID
						}
						if tid != "" {
							turnSettled[tid] = td
						}
						if targetDeliveryID == "" {
							resp.Body.Close()
							return extractReply(td, tid, partsByID, replyPartsByTurn)
						}
					}
				case "delivery.settled":
					var dd deliveryData
					if err := json.Unmarshal(fact.Data, &dd); err == nil {
						if targetDeliveryID != "" && dd.DeliveryID == targetDeliveryID {
							cp := dd
							settledDelivery = &cp
						}
					}
				case "session.ended":
					var se sessionEndedData
					if err := json.Unmarshal(fact.Data, &se); err == nil {
						resp.Body.Close()
						return "", fmt.Errorf("session ended (%s): %v", se.Outcome, se.Error)
					}
				}
			}

			if settledDelivery != nil {
				tid := settledDelivery.TurnID
				if tid == "" {
					tid = deliveryTurn
				}
				if td, ok := turnSettled[tid]; ok {
					resp.Body.Close()
					return extractReply(td, tid, partsByID, replyPartsByTurn)
				}
				if settledDelivery.Outcome == "failed" || settledDelivery.Outcome == "rejected" || settledDelivery.Outcome == "ignored" {
					resp.Body.Close()
					return "", fmt.Errorf("delivery settled with outcome %s", settledDelivery.Outcome)
				}
			}
		}

		scanErr := scanner.Err()
		resp.Body.Close()

		if leaseEnded {
			continue
		}
		if scanErr != nil {
			return "", scanErr
		}
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		return "", errors.New("stream closed before turn settled")
	}
}

func extractReply(
	td turnSettledData,
	turnID string,
	partsByID map[string]contentCompletedData,
	replyPartsByTurn map[string][]string,
) (string, error) {
	if td.Outcome != "completed" {
		return "", fmt.Errorf("turn settled with outcome %q: %v", td.Outcome, td.Error)
	}

	var chunks []string
	for _, partID := range td.Reply {
		if part, ok := partsByID[partID]; ok && strings.TrimSpace(part.Value) != "" {
			chunks = append(chunks, strings.TrimSpace(part.Value))
		}
	}
	if len(chunks) > 0 {
		return strings.Join(chunks, "\n\n"), nil
	}

	if fallback := replyPartsByTurn[turnID]; len(fallback) > 0 {
		return strings.TrimSpace(strings.Join(fallback, "\n\n")), nil
	}

	return "", errors.New("turn completed with empty reply")
}

func writeJSONError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	eveURL := strings.TrimRight(os.Getenv("EVE_URL"), "/")
	if eveURL == "" {
		eveURL = "http://127.0.0.1:21339"
	}

	srv := &server{
		eveURL: eveURL,
		httpClient: &http.Client{
			Transport: &http.Transport{
				MaxIdleConns:        64,
				MaxIdleConnsPerHost: 64,
				IdleConnTimeout:     90 * time.Second,
			},
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/chat", srv.handleChat)

	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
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

	log.Printf("Kitebase Go backend listening on :%s (eve=%s)", port, eveURL)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server error: %v", err)
	}
}
