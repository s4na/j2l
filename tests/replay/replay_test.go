//go:build quint

package replay

import (
	"bufio"
	"database/sql"
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	_ "github.com/mattn/go-sqlite3"
	"github.com/s4na/japanese2lean/framework"
)

type integer struct {
	Value string `json:"#bigint"`
}
type step struct {
	Action string  `json:"mbt::actionTaken"`
	Stock  integer `json:"v0"`
	Sold   integer `json:"v1"`
	PostOK bool    `json:"postOk"`
}

func trace(t *testing.T, dir string) []step {
	data, err := os.ReadFile(filepath.Join(dir, "trace.json"))
	if err != nil {
		t.Fatal(err)
	}
	var itf struct {
		Meta   struct{ Status string } `json:"#meta"`
		States []step
	}
	if err = json.Unmarshal(data, &itf); err != nil {
		t.Fatal(err)
	}
	states := itf.States
	if itf.Meta.Status != "ok" || len(states) != 81 || states[0].Action != "init" {
		t.Fatal("incomplete Quint trace")
	}
	seen := map[string]bool{}
	for i, s := range states {
		if !s.PostOK {
			t.Fatalf("step %d: postcondition failed", i)
		}
		if i > 0 {
			seen[states[i-1].Stock.Value+"/"+s.Action] = true
		}
	}
	for n := 0; n <= 3; n++ {
		for k := 0; k < 4; k++ {
			if (k < 2 && n > 0 || k >= 2 && n < 3) && !seen[fmt.Sprintf("%d/move%d", n, k)] {
				t.Fatalf("trace misses stock=%d move%d", n, k)
			}
		}
	}
	return states
}

type app struct {
	url    string
	db     *sql.DB
	client *http.Client
}

func start(t *testing.T, dir, lang string) *app {
	dbPath := filepath.Join(t.TempDir(), "tickets.sqlite")
	cmd := exec.Command(filepath.Join(dir, "shop"), "-state", dbPath)
	if lang == "rails" {
		rails := func(args ...string) *exec.Cmd {
			c := exec.Command("bundle", append([]string{"exec"}, args...)...)
			c.Dir = "../demo-rails-app"
			c.Env = append(os.Environ(), "RAILS_ENV=test", "TICKET_DB="+dbPath)
			return c
		}
		if out, err := rails("bin/rails", "db:migrate").CombinedOutput(); err != nil {
			t.Fatalf("%v: %s", err, out)
		}
		cmd = rails("ruby", "server.rb")
	}
	cmd.Stderr = os.Stderr
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	lines := bufio.NewScanner(stdout)
	if !lines.Scan() || !strings.HasPrefix(lines.Text(), "http://127.0.0.1:") {
		t.Fatalf("server startup failed: %s %v", lines.Text(), lines.Err())
	}
	db, err := sql.Open("sqlite3", dbPath+"?mode=rw&_busy_timeout=5000")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	return &app{lines.Text() + "/api/orders?qty=1", db, &http.Client{Timeout: 10 * time.Second}}
}

type response struct {
	Stock  *int
	Orders []int
	status int
	id     string
	err    error
}

func (a *app) request(method, id string) response {
	return a.requestWithBody(method, id, "")
}

func (a *app) requestWithBody(method, id, body string) response {
	r := response{id: id}
	req, err := http.NewRequest(method, a.url, strings.NewReader(body))
	if err != nil {
		r.err = err
		return r
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Idempotency-Key", id)
	res, err := a.client.Do(req)
	if err != nil {
		r.err = err
		return r
	}
	defer res.Body.Close()
	r.status = res.StatusCode
	if r.status != 500 {
		r.err = json.NewDecoder(res.Body).Decode(&r)
	}
	return r
}

func (r response) check(t *testing.T, status int, s step) {
	t.Helper()
	if r.err != nil || r.status != status {
		t.Fatalf("id %q: expected HTTP %d, got %d (%v)", r.id, status, r.status, r.err)
	}
	if status == 500 {
		return
	}
	if r.Stock == nil || r.Orders == nil {
		t.Fatalf("missing HTTP state for %q", r.id)
	}
	if strconv.Itoa(*r.Stock) != s.Stock.Value || strconv.Itoa(len(r.Orders)) != s.Sold.Value {
		t.Fatalf("expected %+v, got HTTP stock=%v orders=%v", s, *r.Stock, r.Orders)
	}
	for _, qty := range r.Orders {
		if qty != 1 {
			t.Fatalf("unexpected quantities %v", r.Orders)
		}
	}
}

// Either request may win. Only the winner should have a persistent order.
func (a *app) race(t *testing.T, first, second string, s step) []response {
	var ready sync.WaitGroup
	ready.Add(2)
	results := make(chan response, 2)
	for _, key := range []string{first, second} {
		go func() { ready.Done(); ready.Wait(); results <- a.request("POST", key) }()
	}
	win, lose := <-results, <-results
	if win.status != 201 {
		win, lose = lose, win
	}
	win.check(t, 201, s)
	if first == second {
		lose.check(t, 200, s)
	} else {
		lose.check(t, 409, s)
	}
	return []response{win, lose}
}

func (a *app) verify(t *testing.T, s step, orders map[string]bool) snapshot {
	t.Helper()
	a.request("GET", "").check(t, 200, s)
	var stock int
	if err := a.db.QueryRow("SELECT stock FROM inventory").Scan(&stock); err != nil || strconv.Itoa(stock) != s.Stock.Value {
		t.Fatalf("expected stock %s, got %d (%v)", s.Stock.Value, stock, err)
	}
	rows, err := a.db.Query("SELECT id, qty, cancelled FROM orders")
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	sold := 0
	got := map[string]bool{}
	for rows.Next() {
		var id string
		var qty int
		var cancelled bool
		if err = rows.Scan(&id, &qty, &cancelled); err != nil {
			t.Fatal(err)
		}
		if _, exists := got[id]; exists {
			t.Fatalf("duplicate persisted order %s", id)
		}
		if qty != 1 {
			t.Fatalf("order %s qty=%d", id, qty)
		}
		if !cancelled {
			sold += qty
		}
		got[id] = cancelled
	}
	if err = rows.Err(); err != nil {
		t.Fatal(err)
	}
	if !maps.Equal(got, orders) {
		t.Fatalf("expected cancellations %v, persisted %v", orders, got)
	}
	return snapshot{stock: stock, sold: sold, cancelled: got}
}

func TestQuintReplay(t *testing.T) {
	dir := os.Getenv("REPLAY_DIR")
	if !filepath.IsAbs(dir) {
		t.Fatal("run bash tests/replay/test.sh from the repository root")
	}
	states := trace(t, dir)
	plan, err := framework.Load("../../examples/framework/tickets.json")
	if err != nil {
		t.Fatal(err)
	}
	for _, lang := range []string{"go", "rails"} {
		t.Run(lang, func(t *testing.T) {
			a := start(t, dir, lang)
			orders := map[string]bool{}
			var active []string
			before := a.verify(t, states[0], orders)
			observations := []framework.Observation{before.inventory()}
			var additions, transactions []framework.Observation
			races, duplicates, rollbacks := 0, 0, 0
			for i, s := range states[1:] {
				t.Logf("step %d %s → stock=%s sold=%s", i+1, s.Action, s.Stock.Value, s.Sold.Value)
				id := strconv.Itoa(i)
				var result response
				var concurrent []response
				switch s.Action {
				case "move0":
					switch states[i].Stock.Value {
					case "1":
						concurrent = a.race(t, id+"a", id+"b", s)
						races++
					case "2":
						concurrent = a.race(t, id, id, s)
						duplicates++
					default:
						result = a.request("POST", id)
						result.check(t, 201, s)
					}
					if concurrent != nil {
						result = concurrent[0]
						id = result.id
					}
					active = append(active, id)
					orders[id] = false
				case "move2":
					id = active[len(active)-1]
					result = a.request("DELETE", id)
					result.check(t, 200, s)
					orders[id] = true
					active = active[:len(active)-1]
				case "move1", "move3":
					event, method := "INSERT", "POST"
					if s.Action == "move3" {
						event, method, id = "UPDATE", "DELETE", active[len(active)-1]
					}
					if _, err := a.db.Exec("CREATE TRIGGER interrupt AFTER " + event + " ON orders BEGIN SELECT RAISE(FAIL, 'injected'); END"); err != nil {
						t.Fatal(err)
					}
					result = a.request(method, id)
					result.check(t, 500, s)
					if _, err := a.db.Exec("DROP TRIGGER interrupt"); err != nil {
						t.Fatal(err)
					}
					rollbacks++
				default:
					t.Fatal("unknown action", s.Action)
				}
				after := a.verify(t, s, orders)
				observations = append(observations, after.inventory())
				transactions = append(transactions, before.transaction(after, result, s.Action == "move2" || s.Action == "move3"))
				if concurrent != nil {
					additions = append(additions, before.additions(after, concurrent))
				}
				before = after
			}
			if races == 0 || duplicates == 0 || rollbacks == 0 {
				t.Fatalf("incomplete run: %d races, %d duplicates, %d rollbacks", races, duplicates, rollbacks)
			}
			auditProfile(t, "std:concurrency", additions, races+duplicates)
			auditProfile(t, "std:atomicity", transactions, len(states)-1)
			report, err := plan.Audit(observations, nil, false)
			if err != nil || !report.OK() || report.Counts[framework.Confirmed] != len(states) {
				t.Fatalf("inventory contract: %v %+v", err, report)
			}
			t.Logf("80 steps, 12 transitions, %d last-ticket races, %d duplicate races, %d rollbacks", races, duplicates, rollbacks)
		})
	}
}
