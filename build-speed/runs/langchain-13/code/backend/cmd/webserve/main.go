package main

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

type runtimeConfig struct {
	BackendURL string `json:"backendUrl"`
}

func main() {
	webPort := strings.TrimSpace(os.Getenv("WEB_PORT"))
	if webPort == "" {
		webPort = "3000"
	}
	backendURL := strings.TrimRight(strings.TrimSpace(os.Getenv("BACKEND_URL")), "/")
	if backendURL == "" {
		port := strings.TrimSpace(os.Getenv("PORT"))
		if port == "" {
			port = "8080"
		}
		backendURL = "http://localhost:" + port
	}

	distDir := strings.TrimSpace(os.Getenv("WEB_DIST_DIR"))
	if distDir == "" {
		distDir = "web/dist"
	}
	absDist, err := filepath.Abs(distDir)
	if err != nil {
		log.Fatalf("resolve dist dir: %v", err)
	}

	indexBytes, err := os.ReadFile(filepath.Join(absDist, "index.html"))
	if err != nil {
		log.Fatalf("read index.html: %v", err)
	}

	cfgBytes, err := json.Marshal(runtimeConfig{BackendURL: backendURL})
	if err != nil {
		log.Fatalf("marshal config: %v", err)
	}
	injectScript := `<script>window.__KITEBASE_CONFIG__=` + string(cfgBytes) + `;</script>`
	renderedIndex := strings.Replace(string(indexBytes), "</head>", injectScript+"</head>", 1)

	fileServer := http.FileServer(http.Dir(absDist))

	mux := http.NewServeMux()
	mux.HandleFunc("/config.json", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write(cfgBytes)
	})

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/" || r.URL.Path == "/index.html" {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write([]byte(renderedIndex))
			return
		}
		cleanPath := filepath.Clean(strings.TrimPrefix(r.URL.Path, "/"))
		fullPath := filepath.Join(absDist, cleanPath)
		if info, err := os.Stat(fullPath); err == nil && !info.IsDir() {
			fileServer.ServeHTTP(w, r)
			return
		}
		// SPA fallback
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write([]byte(renderedIndex))
	})

	srv := &http.Server{
		Addr:              ":" + webPort,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		sigCh := make(chan os.Signal, 1)
		signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
		<-sigCh
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
	}()

	log.Printf("Kitebase Web server listening on :%s (BACKEND_URL=%s)", webPort, backendURL)
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("web server failed: %v", err)
	}
}
