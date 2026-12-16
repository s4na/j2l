// Ticket demo for local end-to-end tests. Run a single process per state file.
package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"strconv"
	"sync"
)

type state struct {
	Stock  int   `json:"stock"`
	Orders []int `json:"orders"`
}

type shop struct {
	mu      sync.Mutex
	path    string
	current state
}

func (s *shop) save(next state) error {
	data, err := json.Marshal(next)
	if err != nil {
		return err
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, data, 0600); err != nil {
		return err
	}
	return os.Rename(tmp, s.path)
}

func (s *shop) handle(w http.ResponseWriter, r *http.Request) {
	s.mu.Lock()
	defer s.mu.Unlock()
	w.Header().Set("Cache-Control", "no-store")
	status := http.StatusOK
	if r.Method == http.MethodPost {
		qty, err := strconv.Atoi(r.URL.Query().Get("qty"))
		if err != nil || qty < 1 || qty > 4 || r.Header.Get("Content-Type") != "application/json" {
			http.Error(w, "購入枚数は1〜4枚です", http.StatusBadRequest)
			return
		}
		if qty > s.current.Stock {
			status = http.StatusConflict
		} else {
			next := state{Stock: s.current.Stock - qty, Orders: append(s.current.Orders, qty)}
			if err := s.save(next); err != nil {
				http.Error(w, "保存に失敗しました", http.StatusInternalServerError)
				return
			}
			s.current = next
			status = http.StatusCreated
		}
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(s.current); err != nil {
		log.Print(err)
	}
}

func main() {
	path := flag.String("state", "dist/orders.json", "注文の保存先")
	flag.Parse()
	s := shop{path: *path, current: state{Stock: 3, Orders: []int{}}}
	if data, err := os.ReadFile(*path); err == nil {
		if err := json.Unmarshal(data, &s.current); err != nil {
			log.Fatal(err)
		}
	} else if !errors.Is(err, os.ErrNotExist) {
		log.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/orders", s.handle)
	mux.HandleFunc("POST /api/orders", s.handle)
	for url, path := range map[string]string{"/{$}": "index.html", "/app.js": "dist/app.js", "/solid.js": "node_modules/solid-js/dist/solid.js"} {
		mux.HandleFunc("GET "+url, func(w http.ResponseWriter, r *http.Request) { http.ServeFile(w, r, path) })
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println("http://" + listener.Addr().String())
	log.Fatal(http.Serve(listener, mux))
}
