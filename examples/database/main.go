//go:build databases

// Run with go run -tags databases ./examples/database from the repository root.
package main

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"fmt"
	"log"
	"net/url"
	"os"
	"slices"
	"strings"

	"github.com/go-sql-driver/mysql"
	_ "github.com/lib/pq"
)

func check(err error) {
	if err != nil {
		log.Fatal(err)
	}
}

func main() {
	driver := os.Getenv("J2L_DB")
	addr := "127.0.0.1:" + os.Getenv("J2L_DB_PORT")
	password := os.Getenv("J2L_DB_PASSWORD")
	var dsn, lookup string
	switch driver {
	case "mysql":
		cfg := mysql.NewConfig()
		cfg.User, cfg.Passwd, cfg.Net, cfg.Addr, cfg.DBName = "j2l", password, "tcp", addr, "j2l_test"
		dsn = cfg.FormatDSN()
		lookup = "SELECT order_no FROM j2l_orders WHERE id = ?"
	case "postgres":
		u := url.URL{Scheme: driver, Host: addr, User: url.UserPassword("j2l", password),
			Path: "/j2l_test", RawQuery: "hostaddr=127.0.0.1&sslmode=disable"}
		dsn = u.String()
		lookup = "SELECT order_no FROM j2l_orders WHERE id = $1"
	default:
		log.Fatal("J2L_DB must be mysql or postgres")
	}

	ctx := context.Background()
	db, err := sql.Open(driver, dsn)
	check(err)
	defer db.Close()
	// A temporary table belongs to one connection, not to the pool.
	conn, err := db.Conn(ctx)
	check(err)
	defer conn.Close()
	setup, err := os.ReadFile("examples/database/setup.sql")
	check(err)
	for _, stmt := range strings.Split(strings.TrimSpace(string(setup)), "\n") {
		_, err := conn.ExecContext(ctx, stmt)
		check(err)
	}
	query, err := os.ReadFile("examples/database/integrity.sql")
	check(err)
	snapshot := func(row *sql.Row) {
		var result string
		check(row.Scan(&result))
		fmt.Println(result)
	}
	snapshot(conn.QueryRowContext(ctx, string(query)))
	for _, stmt := range []string{
		"UPDATE j2l_orders SET order_no = 101 WHERE id = 2",
		"UPDATE j2l_orders SET customer_id = 99 WHERE id = 2",
	} {
		tx, err := conn.BeginTx(ctx, nil)
		check(err)
		_, err = tx.ExecContext(ctx, stmt)
		check(err)
		snapshot(tx.QueryRowContext(ctx, string(query)))
		check(tx.Rollback())
	}
	for _, partial := range []bool{false, true} {
		const first = "INSERT INTO j2l_orders VALUES (4,104,1)"
		if partial {
			_, err = conn.ExecContext(ctx, first)
			check(err)
		}
		tx, err := conn.BeginTx(ctx, nil)
		check(err)
		if !partial {
			_, err = tx.ExecContext(ctx, first)
			check(err)
		}
		_, err = tx.ExecContext(ctx, "INSERT INTO j2l_orders VALUES (5,105,2)")
		check(err)
		check(tx.Rollback())
		snapshot(conn.QueryRowContext(ctx, string(query)))
	}

	// Record the statement hash and binding evidence at the database/sql boundary.
	observe := func(id int, stmt string, args ...any) {
		var number int
		check(conn.QueryRowContext(ctx, stmt, args...).Scan(&number))
		if number != 100+id {
			log.Fatal("unexpected order")
		}
		check(json.NewEncoder(os.Stdout).Encode(map[string]any{
			"operation": "lookup", "sample": fmt.Sprintf("case%d", id),
			"shape": fmt.Sprintf("%x", sha256.Sum256([]byte(stmt))), "bindings": len(args),
			"bound": slices.Contains(args, any(id)),
		}))
	}
	observe(1, lookup, 1)
	observe(2, lookup, 2)
	observe(3, "SELECT order_no FROM j2l_orders WHERE id = 3")
}
