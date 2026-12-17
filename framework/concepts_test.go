package framework

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestConcepts(t *testing.T) {
	const dir = "../examples/framework"
	p, err := LoadConcepts(dir + "/予約.j2llib")
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(dir + "/reservations.json")
	if err != nil {
		t.Fatal(err)
	}
	rows, err := Observations(data)
	if err != nil {
		t.Fatal(err)
	}
	check := func(records []Observation, want string) {
		t.Helper()
		r, err := p.Audit(records, nil, false)
		if err != nil || r.Total != 2 || r.OK() != (want == Confirmed) || r.Counts[want] == 0 || r.Counts[Proved] != 0 {
			t.Fatalf("want %s, got %+v, %v", want, r, err)
		}
	}
	check(rows, Confirmed)
	check(rows[:1], Unknown)
	rows[1]["取り消しを許可"] = true
	check(rows, Violation)
	rows[1]["操作者"] = "a"
	check(rows, Confirmed)
	rows[0]["残席数"] = 2
	check(rows, Violation)
	delete(rows[0], "残席数")
	check(rows, Unknown)

	model, err := Load(dir + "/reservation-model.json")
	if err != nil {
		t.Fatal(err)
	}
	src, err := model.Expand()
	if err != nil || !strings.Contains(src, "不変 販売済 + 在庫 は 3 と等しい") {
		t.Fatal(src, err)
	}
}

func TestConceptImports(t *testing.T) {
	// Only the entry file determines which observations are required.
	file := filepath.Join(t.TempDir(), "spec.j2llib")
	const header = "ライブラリ 例\n読込 std:security/sql\n性質 例外(対象 真偽値)\n  保証 !対象\n"
	for _, body := range []string{"", "概念 入場\n  属性 年齢 整数\n  制約 年齢 >= 0\n"} {
		if err := os.WriteFile(file, []byte(header+body), 0600); err != nil {
			t.Fatal(err)
		}
		p, err := LoadConcepts(file)
		if body == "" {
			if err == nil || !strings.Contains(err.Error(), "概念がありません") {
				t.Fatalf("expected a missing concept error, got %v", err)
			}
		} else if err != nil || len(p.Checks) != 1 || p.Checks[0].Operation != "入場" {
			t.Fatal(p, err)
		}
	}
}
