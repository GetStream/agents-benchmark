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

	indexBytes, err := os.ReadFile(filepath.Join(distDir, "index.html"))
	if err != nil {
		log.Fatalf("[webserve] failed to read %s/index.html: %v", distDir, err)
	}
	backendJSON, _ := json.Marshal(backendURL)
	configScript := `<script>window.__KITEBASE_BACKEND_URL__=` + string(backendJSON) + `;</script>`
	indexHTML := strings.Replace(string(indexBytes), "</head>", configScript+"</head>", 1)

	fs := http.FileServer(http.Dir(distDir))
	mux := http.NewServeMux()
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write([]byte("window.__KITEBASE_BACKEND_URL__=" + string(backendJSON) + ";\n"))
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/" || r.URL.Path == "/index.html" {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write([]byte(indexHTML))
			return
		}
		target := filepath.Join(distDir, filepath.Clean(r.URL.Path))
		if info, statErr := os.Stat(target); statErr == nil && !info.IsDir() {
			fs.ServeHTTP(w, r)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write([]byte(indexHTML))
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

	log.Printf("[webserve] serving %s on :%s (BACKEND_URL=%s)", distDir, webPort, backendURL)
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("[webserve] server error: %v", err)
	}
}
