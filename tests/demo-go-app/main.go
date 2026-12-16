package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"strconv"

	_ "github.com/mattn/go-sqlite3"
	"github.com/s4na/japanese2lean/framework"
)

type state struct {
	Stock  int   `json:"stock"`
	Orders []int `json:"orders"`
}
type shop struct {
	db    *sql.DB
	guard *framework.Guard
}

func openShop(path string) (*shop, error) {
	guard, err := framework.NewGuard([]string{"std:commerce/sales"}, []framework.Binding{
		{Operation: "注文の保存状態", Property: "販売.在庫", Args: map[string]string{"定員": "=3", "販売済み": "sold", "在庫": "stock"}},
	})
	if err != nil {
		return nil, err
	}
	db, err := sql.Open("sqlite3", path+"?_txlock=immediate&_busy_timeout=5000")
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`CREATE TABLE IF NOT EXISTS inventory(
 id INTEGER PRIMARY KEY CHECK(id=1), stock INTEGER NOT NULL CHECK(stock BETWEEN 0 AND 3));
 INSERT OR IGNORE INTO inventory VALUES (1,3);
 CREATE TABLE IF NOT EXISTS orders (
 id TEXT NOT NULL UNIQUE, qty INTEGER NOT NULL CHECK(qty>0), cancelled INTEGER NOT NULL DEFAULT 0);`)
	if err != nil {
		db.Close()
		return nil, err
	}
	return &shop{db, guard}, nil
}

func snapshot(tx *sql.Tx) (state, error) {
	s := state{Orders: []int{}}
	if err := tx.QueryRow("SELECT stock FROM inventory").Scan(&s.Stock); err != nil {
		return s, err
	}
	rows, err := tx.Query("SELECT qty FROM orders WHERE cancelled=0 ORDER BY rowid")
	if err != nil {
		return s, err
	}
	defer rows.Close()
	for rows.Next() {
		var qty int
		if err := rows.Scan(&qty); err != nil {
			return s, err
		}
		s.Orders = append(s.Orders, qty)
	}
	return s, rows.Err()
}

// The request ID survives cancellation. Replaying a purchase cannot recreate it.
func change(tx *sql.Tx, method, id string, qty int) (int, error) {
	if method == http.MethodGet {
		return http.StatusOK, nil
	}
	var previous int
	var cancelled bool
	err := tx.QueryRow("SELECT qty,cancelled FROM orders WHERE id=?", id).Scan(&previous, &cancelled)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return 0, err
	}
	if method == http.MethodDelete {
		if err != nil {
			return http.StatusNotFound, nil
		}
		if cancelled {
			return http.StatusOK, nil
		}
		if _, err = tx.Exec("UPDATE inventory SET stock=stock+?", previous); err != nil {
			return 0, err
		}
		_, err = tx.Exec("UPDATE orders SET cancelled=1 WHERE id=?", id)
		return http.StatusOK, err
	}
	if err == nil {
		if previous != qty || cancelled {
			return http.StatusConflict, nil
		}
		return http.StatusOK, nil
	}
	result, err := tx.Exec("UPDATE inventory SET stock=stock-? WHERE stock>=?", qty, qty)
	if err != nil {
		return 0, err
	}
	n, err := result.RowsAffected()
	if err != nil {
		return 0, err
	}
	if n == 0 {
		return http.StatusConflict, nil
	}
	_, err = tx.Exec("INSERT INTO orders(id,qty) VALUES (?,?)", id, qty)
	return http.StatusCreated, err
}

func (s *shop) apply(method, id string, qty int) (state, int, error) {
	tx, err := s.db.Begin()
	if err != nil {
		return state{}, 0, err
	}
	defer tx.Rollback()
	status, err := change(tx, method, id, qty)
	if err != nil {
		return state{}, 0, err
	}
	next, err := snapshot(tx)
	if err != nil {
		return state{}, 0, err
	}
	sold := 0
	for _, qty := range next.Orders {
		sold += qty
	}
	if err := s.guard.Validate(framework.Observation{"operation": "注文の保存状態", "stock": next.Stock, "sold": sold}); err != nil {
		return state{}, 0, err
	}
	return next, status, tx.Commit()
}

func (s *shop) handle(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	id := r.Header.Get("Idempotency-Key")
	if r.Method == http.MethodHead {
		r.Method = http.MethodGet
	}
	if r.Method != http.MethodGet && (id == "" || len(id) > 128) {
		http.Error(w, "注文IDが必要です", http.StatusBadRequest)
		return
	}
	qty, err := strconv.Atoi(r.URL.Query().Get("qty"))
	if r.Method == http.MethodPost && (err != nil || qty < 1 || qty > 4 || r.Header.Get("Content-Type") != "application/json") {
		http.Error(w, "購入枚数は1〜4枚です", http.StatusBadRequest)
		return
	}
	result, status, err := s.apply(r.Method, id, qty)
	if err != nil {
		http.Error(w, "保存に失敗しました", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(result); err != nil {
		log.Print(err)
	}
}

func main() {
	path := flag.String("state", "dist/orders.sqlite", "SQLite の保存先")
	flag.Parse()
	s, err := openShop(*path)
	if err != nil {
		log.Fatal(err)
	}
	defer s.db.Close()
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/orders", s.handle)
	mux.HandleFunc("POST /api/orders", s.handle)
	mux.HandleFunc("DELETE /api/orders", s.handle)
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
