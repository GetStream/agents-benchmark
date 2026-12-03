// Command orders-api serves the order fixtures behind get_order_status and
// logs every lookup, one JSON line per call, so acceptance can tell whether
// the tool was really called.
package main

import (
	"encoding/json"
	"flag"
	"log"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

type lookup struct {
	Time    time.Time `json:"time"`
	Raw     string    `json:"raw"`
	OrderID string    `json:"order_id"`
	Found   bool      `json:"found"`
}

func main() {
	addr := flag.String("addr", "127.0.0.1:8090", "address to listen on")
	ordersPath := flag.String("orders", "orders.json", "path to orders.json")
	logPath := flag.String("log", "", "file to append one JSON line per lookup to (default stderr)")
	flag.Parse()

	data, err := os.ReadFile(*ordersPath)
	if err != nil {
		log.Fatalf("reading orders: %v", err)
	}
	var orders []map[string]any
	if err := json.Unmarshal(data, &orders); err != nil {
		log.Fatalf("parsing orders: %v", err)
	}
	byID := make(map[string]map[string]any, len(orders))
	for _, o := range orders {
		id, _ := o["order_id"].(string)
		byID[id] = o
	}

	out := os.Stderr
	if *logPath != "" {
		out, err = os.OpenFile(*logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
		if err != nil {
			log.Fatalf("opening log: %v", err)
		}
	}
	var mu sync.Mutex
	enc := json.NewEncoder(out)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	mux.HandleFunc("GET /orders/{order_id}", func(w http.ResponseWriter, r *http.Request) {
		raw := r.PathValue("order_id")
		id := strings.ToUpper(strings.TrimSpace(raw))
		order, found := byID[id]

		mu.Lock()
		if err := enc.Encode(lookup{Time: time.Now().UTC(), Raw: raw, OrderID: id, Found: found}); err != nil {
			log.Printf("writing log: %v", err)
		}
		mu.Unlock()

		w.Header().Set("Content-Type", "application/json")
		if !found {
			w.WriteHeader(http.StatusNotFound)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": "order_not_found"})
			return
		}
		_ = json.NewEncoder(w).Encode(order)
	})

	log.Printf("orders-api listening on http://%s", *addr)
	log.Fatal(http.ListenAndServe(*addr, mux))
}
