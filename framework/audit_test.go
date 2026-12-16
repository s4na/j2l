package framework

import (
	"os"
	"testing"
)

func TestEvidence(t *testing.T) {
	p, e := Load("../examples/framework/web.json")
	if e != nil {
		t.Fatal(e)
	}
	data, e := os.ReadFile("../examples/framework/events.json")
	if e != nil {
		t.Fatal(e)
	}
	rows, e := Observations(data)
	if e != nil {
		t.Fatal(e)
	}
	check := func(want string, n int, ops ...string) {
		t.Helper()
		r, e := p.Audit(rows, ops, false)
		if e != nil || r.Counts[want] != n || r.OK() != (want == Confirmed) {
			t.Fatal(r, e)
		}
	}
	check(Confirmed, 7)
	rows[0]["allowed"] = false
	rows[1]["allowed"] = true
	check(Violation, 3)
	rows[1]["allowed"] = false
	delete(rows[1], "now")
	check(Unknown, 1)
	rows[1]["now"] = 10
	p.Sources = []string{"app.go"}
	check(Unknown, 1, "編集", "ログアウト", "未登録")
	check(Unknown, 1, "編集")
	rows = rows[:2]
	check(Unknown, 1, "編集", "ログアウト")
}

func TestGuard(t *testing.T) {
	checks := []Binding{{Operation: "変更", Property: "基本.上限", Args: map[string]string{"使用量": "n", "上限": "=2"}}}
	guard, e := NewGuard([]string{"std:stdlib/base"}, checks)
	if e != nil {
		t.Fatal(e)
	}
	checks[0].Args["上限"] = "=5"
	if e = guard.Validate(Observation{"operation": "変更", "n": 2}); e != nil {
		t.Fatal(e)
	}
	for _, row := range []Observation{{"operation": "変更", "n": 3}, {"operation": "追加", "n": 1}, {"operation": "変更"}, {"operation": "変更", "n": "2"}} {
		if guard.Validate(row) == nil {
			t.Fatal(row)
		}
	}
}

func TestInvalidPlan(t *testing.T) {
	for _, args := range []map[string]string{{"使用量": "=1", "上限": "=2"}, {"使用量": "a"}, {"使用量": "a", "上限": "=invalid"}} {
		if _, err := NewGuard([]string{"std:stdlib/base"}, []Binding{{Operation: "*", Property: "基本.上限", Args: args}}); err == nil {
			t.Fatal(args)
		}
	}
}
