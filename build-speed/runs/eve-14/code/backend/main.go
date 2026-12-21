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
	"strconv"
	"strings"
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

type eveSessionResponse struct {
	SessionID string `json:"sessionId"`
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
	Error   any      `json:"error"`
}

type sessionEndedData struct {
	Outcome string `json:"outcome"`
	Error   any    `json:"error"`
}

type server struct {
	eveURL     string
	httpClient *http.Client
}

func writeCORS(w http.ResponseWriter) {
	w.Header().Set("Access-Control-Allow-Origin", "*")
	w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	writeCORS(w)
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeCORS(w)
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve_unreachable"})
		return
	}
	resp, err := s.httpClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve_unreachable"})
		return
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "eve_unhealthy"})
		return
	}

	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *server) handleChat(w http.ResponseWriter, r *http.Request) {
	writeCORS(w)
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method_not_allowed"})
		return
	}

	var reqBody chatRequest
	if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&reqBody); err != nil {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid_json"})
		return
	}
	message := strings.TrimSpace(reqBody.Message)
	if message == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message_required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	reply, err := s.askEve(ctx, message)
	if err != nil {
		log.Printf("chat error: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: err.Error()})
		return
	}

	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) askEve(ctx context.Context, message string) (string, error) {
	bodyBytes, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", err
	}

	createReq, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session", bytes.NewReader(bodyBytes))
	if err != nil {
		return "", err
	}
	createReq.Header.Set("Content-Type", "application/json")

	createResp, err := s.httpClient.Do(createReq)
	if err != nil {
		return "", fmt.Errorf("create session request failed: %w", err)
	}
	defer createResp.Body.Close()

	respBytes, err := io.ReadAll(io.LimitReader(createResp.Body, 1<<20))
	if err != nil {
		return "", fmt.Errorf("read create session response failed: %w", err)
	}
	if createResp.StatusCode < 200 || createResp.StatusCode >= 300 {
		return "", fmt.Errorf("eve create session returned HTTP %d: %s", createResp.StatusCode, strings.TrimSpace(string(respBytes)))
	}

	var sessResp eveSessionResponse
	_ = json.Unmarshal(respBytes, &sessResp)
	sessionID := strings.TrimSpace(sessResp.SessionID)
	if sessionID == "" {
		sessionID = strings.TrimSpace(createResp.Header.Get("x-eve-session-id"))
	}
	if sessionID == "" {
		return "", errors.New("eve did not return a sessionId")
	}

	defer func() {
		go s.endSession(sessionID)
	}()

	partsByID := make(map[string]string)
	replyPhaseOrder := make([]string, 0, 4)
	allTextOrder := make([]string, 0, 4)
	nextStartIndex := 0

	for {
		streamURL := s.eveURL + "/eve/v1/session/" + sessionID + "/stream"
		if nextStartIndex > 0 {
			streamURL += "?startIndex=" + strconv.Itoa(nextStartIndex)
		}

		streamReq, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}
		streamReq.Header.Set("Accept", "application/x-ndjson, application/json")

		streamResp, err := s.httpClient.Do(streamReq)
		if err != nil {
			return "", fmt.Errorf("stream request failed: %w", err)
		}
		if streamResp.StatusCode < 200 || streamResp.StatusCode >= 300 {
			errBody, _ := io.ReadAll(io.LimitReader(streamResp.Body, 16*1024))
			streamResp.Body.Close()
			return "", fmt.Errorf("eve stream returned HTTP %d: %s", streamResp.StatusCode, strings.TrimSpace(string(errBody)))
		}

		reply, reconnect, streamErr := readEveStream(
			streamResp.Body,
			partsByID,
			&replyPhaseOrder,
			&allTextOrder,
			&nextStartIndex,
		)
		streamResp.Body.Close()

		if streamErr != nil {
			return "", streamErr
		}
		if reconnect {
			continue
		}
		return reply, nil
	}
}

func readEveStream(
	body io.Reader,
	partsByID map[string]string,
	replyPhaseOrder *[]string,
	allTextOrder *[]string,
	nextStartIndex *int,
) (string, bool, error) {
	reader := bufio.NewReaderSize(body, 64*1024)

	for {
		lineBytes, err := reader.ReadBytes('\n')
		if len(lineBytes) > 0 {
			trimmed := bytes.TrimSpace(lineBytes)
			if len(trimmed) > 0 {
				var line eveStreamLine
				if jsonErr := json.Unmarshal(trimmed, &line); jsonErr == nil {
					if line.Eve != "" {
						switch line.Eve {
						case "stream.lease-ended":
							return "", true, nil
						case "stream.ended":
							return assembleFallbackReply(partsByID, *replyPhaseOrder, *allTextOrder), false, nil
						default:
							// heartbeat or other transport notice
						}
					} else if len(line.Facts) > 0 {
						*nextStartIndex = *nextStartIndex + 1
						for _, fact := range line.Facts {
							switch fact.Type {
							case "content.completed":
								var cd contentCompletedData
								if json.Unmarshal(fact.Data, &cd) == nil && cd.Kind == "text" {
									if cd.PartID != "" {
										if _, exists := partsByID[cd.PartID]; !exists {
											*allTextOrder = append(*allTextOrder, cd.PartID)
											if cd.Phase == "reply" {
												*replyPhaseOrder = append(*replyPhaseOrder, cd.PartID)
											}
										}
										partsByID[cd.PartID] = cd.Value
									}
								}
							case "turn.settled":
								var td turnSettledData
								if json.Unmarshal(fact.Data, &td) == nil {
									if td.Outcome == "completed" {
										reply := assembleReply(td.Reply, partsByID, *replyPhaseOrder, *allTextOrder)
										return reply, false, nil
									}
									return "", false, fmt.Errorf("eve turn %s ended with outcome %q", td.TurnID, td.Outcome)
								}
							case "session.ended":
								var sd sessionEndedData
								if json.Unmarshal(fact.Data, &sd) == nil {
									if sd.Outcome == "failed" {
										return "", false, fmt.Errorf("eve session failed: %v", sd.Error)
									}
									return assembleFallbackReply(partsByID, *replyPhaseOrder, *allTextOrder), false, nil
								}
							}
						}
					}
				}
			}
		}

		if err != nil {
			if errors.Is(err, io.EOF) {
				fallback := assembleFallbackReply(partsByID, *replyPhaseOrder, *allTextOrder)
				if fallback != "" {
					return fallback, false, nil
				}
				return "", false, errors.New("eve stream closed before turn settled")
			}
			return "", false, fmt.Errorf("read eve stream failed: %w", err)
		}
	}
}

func assembleReply(
	replyIDs []string,
	partsByID map[string]string,
	replyPhaseOrder []string,
	allTextOrder []string,
) string {
	if len(replyIDs) > 0 {
		chunks := make([]string, 0, len(replyIDs))
		for _, id := range replyIDs {
			if text, ok := partsByID[id]; ok && strings.TrimSpace(text) != "" {
				chunks = append(chunks, strings.TrimSpace(text))
			}
		}
		if len(chunks) > 0 {
			return strings.Join(chunks, "\n\n")
		}
	}
	return assembleFallbackReply(partsByID, replyPhaseOrder, allTextOrder)
}

func assembleFallbackReply(
	partsByID map[string]string,
	replyPhaseOrder []string,
	allTextOrder []string,
) string {
	order := replyPhaseOrder
	if len(order) == 0 {
		order = allTextOrder
	}
	chunks := make([]string, 0, len(order))
	for _, id := range order {
		if text, ok := partsByID[id]; ok && strings.TrimSpace(text) != "" {
			chunks = append(chunks, strings.TrimSpace(text))
		}
	}
	return strings.Join(chunks, "\n\n")
}

func (s *server) endSession(sessionID string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.eveURL+"/eve/v1/session/"+sessionID+"/end", bytes.NewReader([]byte("{}")))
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
			Transport: &http.Transport{
				MaxIdleConns:        100,
				MaxIdleConnsPerHost: 100,
				IdleConnTimeout:     90 * time.Second,
			},
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/health", s.handleHealth)
	mux.HandleFunc("/chat", s.handleChat)

	httpSrv := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	log.Printf("Go backend listening on :%s (EVE_URL=%s)", port, eveURL)
	if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("server failed: %v", err)
	}
}
