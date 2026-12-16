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

// Keep the reviewed statement independent of the application's query.
const orderLookupSQL = "SELECT qty,cancelled FROM orders WHERE id=?"

func orderLookups(t *testing.T) (*sql.Tx, *observedSQLite) {
	t.Helper()
	connector := &observedSQLite{path: filepath.Join(t.TempDir(), "test.sqlite")}
	s, err := openShop(connector.path)
	if err != nil {
		t.Fatal(err)
	}
	if err = s.db.Close(); err != nil {
		t.Fatal(err)
	}
	db := sql.OpenDB(connector)
	t.Cleanup(func() { db.Close() })
	tx, err := db.Begin()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { tx.Rollback() })

	// change runs one lookup per new order. Keep the later inventory and
	// order snapshots in apply out of this observation.
	for _, input := range []struct{ sample, key string }{{"first", "order'a"}, {"second", "order-b"}} {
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

	return tx, connector
}

func TestOrderLookupBindings(t *testing.T) {
	_, connector := orderLookups(t)
	guard, err := framework.NewGuard([]string{"std:security/sql"}, []framework.Binding{{
		Operation: "Goの注文検索", Property: "SQL.登録した文の実行",
		Args: map[string]string{
			"登録した文": fmt.Sprintf(`="%x"`, sha256.Sum256([]byte(orderLookupSQL))), "登録した引数の数": "=1",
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

func TestSecuritySQL(t *testing.T) {
	plan, err := profiles.Load("std:security")
	if err != nil {
		t.Fatal(err)
	}
	// Retain the first lookup, then vary only the second one. All statements
	// must execute successfully, including the one with a fixed literal.
	for _, tc := range []struct {
		name, query string
		args        []any
		want        []string
	}{
		{"引数で渡す", orderLookupSQL, []any{"order-b"}, nil},
		{"IDを文に直接記載", "SELECT qty,cancelled FROM orders WHERE id='order-b'", nil,
			[]string{"SQL.登録した文の実行", "SQL.文の一致"}},
		{"別のIDを渡す", orderLookupSQL, []any{"order'a"}, []string{"SQL.登録した文の実行"}},
		{"引数を追加", orderLookupSQL + " AND qty=?", []any{"order-b", 1},
			[]string{"SQL.登録した文の実行", "SQL.文の一致"}},
		{"引数を保ったまま文を変更", orderLookupSQL + " AND cancelled=0", []any{"order-b"},
			[]string{"SQL.登録した文の実行", "SQL.文の一致"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tx, connector := orderLookups(t)
			connector.rows = connector.rows[:1]
			connector.sample, connector.key = "second", "order-b"
			var qty, cancelled int
			if err := tx.QueryRow(tc.query, tc.args...).Scan(&qty, &cancelled); err != nil {
				t.Fatal(err)
			}
			if len(connector.rows) != 2 {
				t.Fatalf("expected two lookups, got %d", len(connector.rows))
			}
			for _, row := range connector.rows {
				row["operation"], row["query"] = "SQL", "注文検索"
				row["expectedShape"] = fmt.Sprintf("%x", sha256.Sum256([]byte(orderLookupSQL)))
				row["expectedBindings"] = 1
			}
			// The other two operations are fixed controls, not SQLite observations.
			rows := append(connector.rows,
				framework.Observation{"operation": "応答", "authenticated": true, "owner": true, "delegated": false,
					"allowed": true, "present": true, "fields": []any{"id"}, "allowedFields": []any{"id"}},
				framework.Observation{"operation": "テキスト表示", "expected": "注文", "displayed": "注文", "children": 0})
			report, err := plan.Audit(rows, nil, false)
			if err != nil || report.OK() != (len(tc.want) == 0) || report.Counts[framework.Unknown] != 0 {
				t.Fatalf("audit: %v, %+v", err, report)
			}
			var got []string
			for _, result := range report.Results {
				if result.Status == framework.Violation {
					if result.Row != 2 || (result.Property == "SQL.文の一致" && result.Baseline != 1) {
						t.Fatalf("wrong lookup: %+v", result)
					}
					got = append(got, result.Property)
				}
			}
			slices.Sort(got)
			slices.Sort(tc.want)
			if !slices.Equal(got, tc.want) {
				t.Fatalf("violations %v, want %v", got, tc.want)
			}
		})
	}
}
