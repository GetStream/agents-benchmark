package main

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	port := os.Getenv("WEB_PORT")
	if port == "" {
		port = "3000"
	}
	distDir := os.Getenv("WEB_DIST_DIR")
	if distDir == "" {
		distDir = "web/dist"
	}
	backendURL := strings.TrimRight(os.Getenv("BACKEND_URL"), "/")

	mux := http.NewServeMux()
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		encoded, _ := json.Marshal(map[string]string{
			"backendUrl": backendURL,
		})
		_, _ = fmt.Fprintf(w, "window.__KITEBASE_CONFIG__ = %s;\n", string(encoded))
	})

	fileServer := http.FileServer(http.Dir(distDir))
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		cleaned := filepath.Clean(r.URL.Path)
		if cleaned != "/" {
			target := filepath.Join(distDir, cleaned)
			if info, err := os.Stat(target); err == nil && !info.IsDir() {
				fileServer.ServeHTTP(w, r)
				return
			}
		}
		http.ServeFile(w, r, filepath.Join(distDir, "index.html"))
	})

	log.Printf("Kitebase Web server listening on :%s (dist=%s backend=%s)", port, distDir, backendURL)
	if err := http.ListenAndServe(":"+port, mux); err != nil {
		log.Fatalf("web server error: %v", err)
	}
}
