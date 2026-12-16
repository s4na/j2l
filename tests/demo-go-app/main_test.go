package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func newShop(t *testing.T) *shop {
	t.Helper()
	s, err := openShop(filepath.Join(t.TempDir(), "orders.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.db.Close() })
	return s
}

// SQLite triggers force a real statement failure after changing inventory.
func failWrite(t *testing.T, s *shop, event string) {
	t.Helper()
	_, err := s.db.Exec("CREATE TRIGGER interrupt " + event + " ON orders BEGIN SELECT RAISE(ABORT, 'injected'); END")
	if err != nil {
		t.Fatal(err)
	}
}

func TestReplay(t *testing.T) {
	data, err := exec.Command("../../bin/jpl", "explore", "../../systems/販売.jpl").Output()
	if err != nil {
		t.Fatal(err)
	}
	var paths []struct{ Steps, State []string }
	if err := json.Unmarshal(data, &paths); err != nil {
		t.Fatal(err)
	}
	if len(paths) != 12 {
		t.Fatalf("expected 12 transitions, got %d", len(paths))
	}
	for _, path := range paths {
		t.Run(strings.Join(path.Steps, "→"), func(t *testing.T) {
			s := newShop(t)
			var ids []string
			for i, label := range path.Steps {
				rollback := strings.HasSuffix(label, "（取消）")
				method, id, event := http.MethodPost, strconv.Itoa(i), "AFTER INSERT"
				switch strings.TrimSuffix(label, "（取消）") {
				case "購入":
					if !rollback {
						ids = append(ids, id)
					}
				case "キャンセル":
					method, id, event = http.MethodDelete, ids[len(ids)-1], "AFTER UPDATE"
					if !rollback {
						ids = ids[:len(ids)-1]
					}
				default:
					t.Fatal(label)
				}
				if rollback {
					failWrite(t, s, event)
				}
				_, status, err := s.apply(method, id, 1)
				if rollback {
					if err == nil || !strings.Contains(err.Error(), "injected") {
						t.Fatalf("missing rollback: %v", err)
					}
					if _, err := s.db.Exec("DROP TRIGGER interrupt"); err != nil {
						t.Fatal(err)
					}
				} else if err != nil || status >= 300 {
					t.Fatal(status, err)
				}
			}
			got, _, err := s.apply(http.MethodGet, "", 0)
			if err != nil {
				t.Fatal(err)
			}
			sold := 0
			for _, qty := range got.Orders {
				sold += qty
			}
			if fmt.Sprint(path.State) != fmt.Sprint([]int{got.Stock, sold}) || len(got.Orders) != len(ids) {
				t.Fatalf("expected %v, got %+v", path.State, got)
			}
		})
	}
}

func TestRetryAndCancel(t *testing.T) {
	s := newShop(t)
	failWrite(t, s, "BEFORE INSERT")
	if _, _, err := s.apply("POST", "a", 2); err == nil {
		t.Fatal("missing failure")
	}
	if _, err := s.db.Exec("DROP TRIGGER interrupt"); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		verb                      string
		qty, status, stock, count int
	}{
		{"GET", 0, 200, 3, 0}, {"POST", 2, 201, 1, 1}, {"POST", 2, 200, 1, 1},
		{"POST", 1, 409, 1, 1}, {"DELETE", 0, 200, 3, 0}, {"DELETE", 0, 200, 3, 0}, {"POST", 2, 409, 3, 0},
	} {
		got, status, err := s.apply(tc.verb, "a", tc.qty)
		if err != nil || status != tc.status || got.Stock != tc.stock || len(got.Orders) != tc.count {
			t.Fatalf("%+v got %+v %d %v", tc, got, status, err)
		}
	}
}

func TestGuardRollsBack(t *testing.T) {
	s := newShop(t)
	// Simulate a second writer in the same transaction changing the stock twice.
	_, err := s.db.Exec("CREATE TRIGGER decrement_twice AFTER INSERT ON orders BEGIN UPDATE inventory SET stock=stock-1; END")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = s.apply("POST", "a", 1); err == nil || !strings.Contains(err.Error(), "保証違反") {
		t.Fatalf("guard did not refuse invalid state: %v", err)
	}
	got, _, err := s.apply("GET", "", 0)
	if err != nil || got.Stock != 3 || len(got.Orders) != 0 {
		t.Fatal(got, err)
	}
}
