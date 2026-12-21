package main

import (
	"context"
	"encoding/json"
	"flag"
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
	distDir := flag.String("dir", "web/dist", "Path to built web assets")
	flag.Parse()

	port := os.Getenv("WEB_PORT")
	if port == "" {
		port = "3000"
	}
	backendURL := strings.TrimRight(os.Getenv("BACKEND_URL"), "/")

	absDist, err := filepath.Abs(*distDir)
	if err != nil {
		log.Fatalf("resolve dist dir: %v", err)
	}

	fs := http.FileServer(http.Dir(absDist))
	mux := http.NewServeMux()

	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		cfg, _ := json.Marshal(map[string]string{
			"backendUrl": backendURL,
		})
		_, _ = w.Write([]byte("window.__KITEBASE_CONFIG__ = " + string(cfg) + ";\n"))
	})

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		cleanPath := filepath.Clean(r.URL.Path)
		if cleanPath == "/" {
			http.ServeFile(w, r, filepath.Join(absDist, "index.html"))
			return
		}
		target := filepath.Join(absDist, strings.TrimPrefix(cleanPath, "/"))
		if info, err := os.Stat(target); err == nil && !info.IsDir() {
			fs.ServeHTTP(w, r)
			return
		}
		http.ServeFile(w, r, filepath.Join(absDist, "index.html"))
	})

	server := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		log.Printf("Kitebase Web server listening on :%s (dir=%s, backend=%s)", port, absDist, backendURL)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("web server failed: %v", err)
		}
	}()

	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = server.Shutdown(ctx)
}
