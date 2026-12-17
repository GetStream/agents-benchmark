package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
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
	webPort := os.Getenv("WEB_PORT")
	if webPort == "" {
		webPort = "3000"
	}

	backendURL := strings.TrimRight(os.Getenv("BACKEND_URL"), "/")
	if backendURL == "" {
		port := os.Getenv("PORT")
		if port == "" {
			port = "8080"
		}
		backendURL = "http://localhost:" + port
	}

	distDir := os.Getenv("WEB_DIST_DIR")
	if distDir == "" {
		distDir = "web/dist"
	}

	cfgBytes, _ := json.Marshal(map[string]string{
		"backendUrl": backendURL,
	})
	configJS := fmt.Sprintf("window.__KITEBASE_CONFIG__ = %s;\n", string(cfgBytes))

	fs := http.FileServer(http.Dir(distDir))

	mux := http.NewServeMux()
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write([]byte(configJS))
	})

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		cleanPath := filepath.Clean(r.URL.Path)
		target := filepath.Join(distDir, cleanPath)
		info, err := os.Stat(target)
		if err == nil && !info.IsDir() {
			fs.ServeHTTP(w, r)
			return
		}
		http.ServeFile(w, r, filepath.Join(distDir, "index.html"))
	})

	httpServer := &http.Server{
		Addr:              ":" + webPort,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("Kitebase Web server listening on :%s (backend=%s, dist=%s)", webPort, backendURL, distDir)
		if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("web server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = httpServer.Shutdown(ctx)
}
