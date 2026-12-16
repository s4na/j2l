package main

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"database/sql/driver"
	"fmt"
	"net/http"
	"path/filepath"
	"slices"
	"testing"

	"github.com/mattn/go-sqlite3"
	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/profiles"
)

// This connector observes database/sql's calls to SQLite without replacing
// the database or changing the application's query.
type observedSQLite struct {
	path   string
	sample string
	key    string
	rows   []framework.Observation
}

func (db *observedSQLite) Driver() driver.Driver { return &sqlite3.SQLiteDriver{} }

func (db *observedSQLite) Connect(context.Context) (driver.Conn, error) {
	conn, err := db.Driver().Open(db.path)
	if err != nil {
		return nil, err
	}
	return &observedConn{conn.(*sqlite3.SQLiteConn), db}, nil
}

type observedConn struct {
	*sqlite3.SQLiteConn
	db *observedSQLite
}

func (c *observedConn) QueryContext(ctx context.Context, query string, args []driver.NamedValue) (driver.Rows, error) {
	rows, err := c.SQLiteConn.QueryContext(ctx, query, args)
	if err == nil {
		c.db.rows = append(c.db.rows, framework.Observation{
			"operation": "Goの注文検索",
			"sample":    c.db.sample,
			"shape":     fmt.Sprintf("%x", sha256.Sum256([]byte(query))),
			"bindings":  len(args),
			"bound":     slices.ContainsFunc(args, func(arg driver.NamedValue) bool { return arg.Value == c.db.key }),
		})
	}
	return rows, err
}

func TestOrderLookupBindings(t *testing.T) {
	connector := &observedSQLite{path: filepath.Join(t.TempDir(), "test.sqlite")}
	s, err := openShop(connector.path)
	if err != nil {
		t.Fatal(err)
	}
	if err = s.db.Close(); err != nil {
		t.Fatal(err)
	}
	db := sql.OpenDB(connector)
	defer db.Close()
	tx, err := db.Begin()
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()

	// change runs one lookup per new order. Keep the later inventory and
	// order snapshots in apply out of this observation.
	for _, input := range []struct{ sample, key string }{{"first", "order-a"}, {"second", "order-b"}} {
		connector.sample, connector.key = input.sample, input.key
		before := len(connector.rows)
		status, err := change(tx, http.MethodPost, connector.key, 1)
		if err != nil || status != http.StatusCreated {
			t.Fatalf("create order: status %d, error %v", status, err)
		}
		if len(connector.rows) != before+1 {
			t.Fatal("expected exactly one order lookup")
		}
	}

	// Pin the reviewed statement separately from the observed driver calls.
	const expected = "SELECT qty,cancelled FROM orders WHERE id=?"
	guard, err := framework.NewGuard([]string{"std:security/sql"}, []framework.Binding{{
		Operation: "Goの注文検索", Property: "SQL.登録した文の実行",
		Args: map[string]string{
			"登録した文": fmt.Sprintf(`="%x"`, sha256.Sum256([]byte(expected))), "登録した引数の数": "=1",
			"実行した文": "shape", "引数の数": "bindings", "入力を渡した": "bound",
		},
	}})
	if err != nil {
		t.Fatal(err)
	}
	for _, row := range connector.rows {
		if err := guard.Validate(row); err != nil {
			t.Fatal(err)
		}
	}

	plan, err := profiles.Load("std:sql")
	if err != nil {
		t.Fatal(err)
	}
	report, err := plan.Audit(connector.rows, nil, false)
	if err != nil || !report.OK() || report.Total != 1 || report.Checked != 1 {
		t.Fatalf("order lookup bindings: %v, %+v", err, report)
	}
}
