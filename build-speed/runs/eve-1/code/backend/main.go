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
	"path/filepath"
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

type eveHealthResponse struct {
	OK     bool   `json:"ok"`
	Status string `json:"status"`
}

type eveSessionResponse struct {
	OK         bool   `json:"ok"`
	SessionID  string `json:"sessionId"`
	DeliveryID string `json:"deliveryId"`
	Code       string `json:"code"`
	Error      string `json:"error"`
}

type eveStreamLine struct {
	Eve   string          `json:"$eve"`
	At    string          `json:"at"`
	Facts []eveStreamFact `json:"facts"`
}

type eveStreamFact struct {
	Type  string          `json:"type"`
	Scope eveStreamScope  `json:"scope"`
	Data  json.RawMessage `json:"data"`
}

type eveStreamScope struct {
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
	Kind   string `json:"kind"`
	PartID string `json:"partId"`
	Phase  string `json:"phase"`
	Value  string `json:"value"`
}

type turnSettledData struct {
	TurnID  string   `json:"turnId"`
	Outcome string   `json:"outcome"`
	Reply   []string `json:"reply"`
	Error   struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

type deliverySettledData struct {
	DeliveryID string `json:"deliveryId"`
	Outcome    string `json:"outcome"`
	TurnID     string `json:"turnId"`
}

type server struct {
	eveURL     string
	httpClient *http.Client
	streamHTTP *http.Client
}

func newServer(eveURL string) *server {
	return &server{
		eveURL: strings.TrimRight(eveURL, "/"),
		httpClient: &http.Client{
			Timeout: 15 * time.Second,
		},
		streamHTTP: &http.Client{
			Timeout: 0, // controlled via request context
		},
	}
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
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

func (s *server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeJSON(w, http.StatusMethodNotAllowed, errorResponse{Error: "method not allowed"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.eveURL+"/eve/v1/health", nil)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "failed to construct health request"})
		return
	}

	resp, err := s.httpClient.Do(req)
	if err != nil {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent runtime unavailable"})
		return
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent runtime not ready"})
		return
	}

	var health eveHealthResponse
	if err := json.NewDecoder(resp.Body).Decode(&health); err != nil || !health.OK || health.Status != "ready" {
		writeJSON(w, http.StatusServiceUnavailable, errorResponse{Error: "agent runtime not ready"})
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

	msg := strings.TrimSpace(reqBody.Message)
	if msg == "" {
		writeJSON(w, http.StatusBadRequest, errorResponse{Error: "message is required"})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()

	incomingSessionID := strings.TrimSpace(r.Header.Get("X-Session-Id"))
	sessionID, deliveryID, err := s.sendToEve(ctx, incomingSessionID, msg)
	if err != nil {
		log.Printf("error sending message to eve: %v", err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to send message to agent"})
		return
	}

	reply, err := s.awaitReply(ctx, sessionID, deliveryID)
	if err != nil {
		log.Printf("error awaiting reply from eve (session=%s delivery=%s): %v", sessionID, deliveryID, err)
		writeJSON(w, http.StatusBadGateway, errorResponse{Error: "failed to get agent reply"})
		return
	}

	w.Header().Set("X-Session-Id", sessionID)
	writeJSON(w, http.StatusOK, chatResponse{Reply: reply})
}

func (s *server) sendToEve(ctx context.Context, sessionID string, message string) (string, string, error) {
	payload, err := json.Marshal(map[string]string{"message": message})
	if err != nil {
		return "", "", err
	}

	if sessionID != "" {
		endpoint := fmt.Sprintf("%s/eve/v1/session/%s", s.eveURL, url.PathEscape(sessionID))
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(payload))
		if err != nil {
			return "", "", err
		}
		req.Header.Set("Content-Type", "application/json")

		resp, err := s.httpClient.Do(req)
		if err != nil {
			return "", "", err
		}
		body, _ := io.ReadAll(resp.Body)
		resp.Body.Close()

		if resp.StatusCode >= 200 && resp.StatusCode < 300 {
			var res eveSessionResponse
			if err := json.Unmarshal(body, &res); err != nil {
				return "", "", err
			}
			if res.DeliveryID == "" {
				return "", "", errors.New("eve returned empty deliveryId")
			}
			return sessionID, res.DeliveryID, nil
		}
		if resp.StatusCode != http.StatusConflict {
			return "", "", fmt.Errorf("eve follow-up failed (%d): %s", resp.StatusCode, string(body))
		}
		// 409 session_not_active: fall through and create a fresh session
	}

	endpoint := s.eveURL + "/eve/v1/session"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(payload))
	if err != nil {
		return "", "", err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := s.httpClient.Do(req)
	if err != nil {
		return "", "", err
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", fmt.Errorf("eve create session failed (%d): %s", resp.StatusCode, string(body))
	}

	var res eveSessionResponse
	if err := json.Unmarshal(body, &res); err != nil {
		return "", "", err
	}
	if res.SessionID == "" || res.DeliveryID == "" {
		return "", "", fmt.Errorf("eve create session missing ids: %s", string(body))
	}
	return res.SessionID, res.DeliveryID, nil
}

func (s *server) awaitReply(ctx context.Context, sessionID string, deliveryID string) (string, error) {
	streamURL := fmt.Sprintf("%s/eve/v1/session/%s/stream", s.eveURL, url.PathEscape(sessionID))

	partsByID := make(map[string]string)
	replyPartsByTurn := make(map[string][]string)
	settledTurns := make(map[string]turnSettledData)
	targetTurnID := ""

	for {
		if ctx.Err() != nil {
			return "", ctx.Err()
		}

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, streamURL, nil)
		if err != nil {
			return "", err
		}
		req.Header.Set("Accept", "application/x-ndjson")

		resp, err := s.streamHTTP.Do(req)
		if err != nil {
			return "", err
		}
		if resp.StatusCode != http.StatusOK {
			body, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			return "", fmt.Errorf("eve stream returned %d: %s", resp.StatusCode, string(body))
		}

		scanner := bufio.NewScanner(resp.Body)
		scanner.Buffer(make([]byte, 64*1024), 10*1024*1024)

		leaseEnded := false
		for scanner.Scan() {
			raw := strings.TrimSpace(scanner.Text())
			if raw == "" {
				continue
			}

			var line eveStreamLine
			if err := json.Unmarshal([]byte(raw), &line); err != nil {
				continue
			}

			if line.Eve == "stream.lease-ended" {
				leaseEnded = true
				break
			}
			if line.Eve == "stream.ended" {
				resp.Body.Close()
				if targetTurnID != "" {
					if settled, ok := settledTurns[targetTurnID]; ok {
						return extractReply(settled, partsByID, replyPartsByTurn[targetTurnID])
					}
				}
				return "", errors.New("session stream ended before turn completed")
			}

			for _, fact := range line.Facts {
				switch fact.Type {
				case "turn.started":
					var d turnStartedData
					if json.Unmarshal(fact.Data, &d) == nil && d.Cause.DeliveryID == deliveryID {
						targetTurnID = d.TurnID
					}
				case "delivery.consumed":
					var d deliveryConsumedData
					if json.Unmarshal(fact.Data, &d) == nil && d.DeliveryID == deliveryID {
						targetTurnID = d.TurnID
					}
				case "content.completed":
					var d contentCompletedData
					if json.Unmarshal(fact.Data, &d) == nil && d.Kind == "text" {
						partsByID[d.PartID] = d.Value
						if d.Phase == "reply" && fact.Scope.TurnID != "" {
							replyPartsByTurn[fact.Scope.TurnID] = append(replyPartsByTurn[fact.Scope.TurnID], d.PartID)
						}
					}
				case "turn.settled":
					var d turnSettledData
					if json.Unmarshal(fact.Data, &d) == nil {
						settledTurns[d.TurnID] = d
					}
				case "delivery.settled":
					var d deliverySettledData
					if json.Unmarshal(fact.Data, &d) == nil && d.DeliveryID == deliveryID {
						if d.TurnID != "" {
							targetTurnID = d.TurnID
						}
						if targetTurnID != "" {
							if settled, ok := settledTurns[targetTurnID]; ok {
								resp.Body.Close()
								return extractReply(settled, partsByID, replyPartsByTurn[targetTurnID])
							}
						}
						if d.Outcome != "handled" {
							resp.Body.Close()
							return "", fmt.Errorf("delivery settled with outcome %q", d.Outcome)
						}
					}
				}
			}

			// If targetTurnID was already settled before delivery.settled or in the same line:
			if targetTurnID != "" {
				if settled, ok := settledTurns[targetTurnID]; ok {
					resp.Body.Close()
					return extractReply(settled, partsByID, replyPartsByTurn[targetTurnID])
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
		return "", errors.New("eve stream closed unexpectedly")
	}
}

func extractReply(settled turnSettledData, partsByID map[string]string, fallbackPartIDs []string) (string, error) {
	if settled.Outcome != "completed" {
		msg := settled.Error.Message
		if msg == "" {
			msg = settled.Outcome
		}
		return "", fmt.Errorf("agent turn %s: %s", settled.Outcome, msg)
	}

	ids := settled.Reply
	if len(ids) == 0 {
		ids = fallbackPartIDs
	}

	var chunks []string
	for _, id := range ids {
		if val, ok := partsByID[id]; ok && strings.TrimSpace(val) != "" {
			chunks = append(chunks, strings.TrimSpace(val))
		}
	}
	if len(chunks) == 0 {
		return "", errors.New("agent returned an empty reply")
	}
	return strings.Join(chunks, "\n\n"), nil
}

func newWebHandler(distDir string, backendURL string) (http.Handler, error) {
	indexBytes, err := os.ReadFile(filepath.Join(distDir, "index.html"))
	if err != nil {
		return nil, err
	}
	encodedURL, err := json.Marshal(backendURL)
	if err != nil {
		return nil, err
	}
	configScript := fmt.Sprintf(`<script>window.__BACKEND_URL__=%s;</script></head>`, string(encodedURL))
	injectedIndex := []byte(strings.Replace(string(indexBytes), "</head>", configScript, 1))

	fileServer := http.FileServer(http.Dir(distDir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		cleanPath := filepath.Clean(r.URL.Path)
		if cleanPath == "/" || cleanPath == "/index.html" {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write(injectedIndex)
			return
		}

		fullPath := filepath.Join(distDir, strings.TrimPrefix(cleanPath, "/"))
		info, err := os.Stat(fullPath)
		if err != nil || info.IsDir() {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write(injectedIndex)
			return
		}
		fileServer.ServeHTTP(w, r)
	}), nil
}

func envOr(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func main() {
	port := envOr("PORT", "8080")
	eveURL := envOr("EVE_URL", "http://127.0.0.1:3000")
	webPort := strings.TrimSpace(os.Getenv("WEB_PORT"))
	backendURL := envOr("BACKEND_URL", "http://localhost:"+port)
	webDist := envOr("WEB_DIST", "web/dist")

	srv := newServer(eveURL)

	apiMux := http.NewServeMux()
	apiMux.HandleFunc("/health", srv.handleHealth)
	apiMux.HandleFunc("/chat", srv.handleChat)

	apiServer := &http.Server{
		Addr:              ":" + port,
		Handler:           withCORS(apiMux),
		ReadHeaderTimeout: 10 * time.Second,
	}

	errCh := make(chan error, 2)
	go func() {
		log.Printf("backend listening on http://127.0.0.1:%s (eve=%s)", port, eveURL)
		if err := apiServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- fmt.Errorf("api server: %w", err)
		}
	}()

	var webServer *http.Server
	if webPort != "" {
		webHandler, err := newWebHandler(webDist, backendURL)
		if err != nil {
			log.Fatalf("failed to load web dist from %s: %v", webDist, err)
		}
		webServer = &http.Server{
			Addr:              ":" + webPort,
			Handler:           webHandler,
			ReadHeaderTimeout: 10 * time.Second,
		}
		go func() {
			log.Printf("web app listening on http://127.0.0.1:%s (backend=%s)", webPort, backendURL)
			if err := webServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
				errCh <- fmt.Errorf("web server: %w", err)
			}
		}()
	}

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)

	select {
	case sig := <-sigCh:
		log.Printf("received %s, shutting down...", sig)
	case err := <-errCh:
		log.Fatalf("server error: %v", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = apiServer.Shutdown(ctx)
	if webServer != nil {
		_ = webServer.Shutdown(ctx)
	}
}
