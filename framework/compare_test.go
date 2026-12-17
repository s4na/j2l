package framework

import (
	"strings"
	"testing"
)

const comparePlan = `{"imports":["std:stdlib/base"],"checks":[
 {"operation":"*","scope":"compare","property":"基本.不変","args":{"変更前":"first.n","変更後":"current.n"}}
]}`

func TestCompareFirstPerOperation(t *testing.T) {
	p, err := LoadData([]byte(comparePlan), ".")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := p.Guard(); err == nil {
		t.Fatal("a single observation cannot be compared")
	}
	rows := []Observation{
		{"operation": "b", "n": 2}, {"operation": "a", "n": 3}, {"operation": "b", "n": 2},
		{"operation": "a", "n": 3}, {"operation": "b", "n": 4},
	}
	report, err := p.Audit(rows, nil, false)
	if err != nil || report.OK() || report.Checked != 1 || report.Counts[Violation] != 1 || report.Counts[Confirmed] != 2 {
		t.Fatal(report, err)
	}
	for _, item := range report.Results {
		if item.Status == Violation && (item.Baseline != 1 || item.Row != 5 || item.Operation != "b") {
			t.Fatal(item)
		}
	}
	for _, n := range []int{0, 1, 2, 3, 4} {
		r, e := p.Audit(rows[:n], nil, false)
		if e != nil || r.OK() != (n == 4) || (n < 4 && r.Counts[Unknown] == 0) {
			t.Fatal(n, r, e)
		}
	}
}

func TestInvalidComparison(t *testing.T) {
	for _, s := range []string{
		strings.Replace(comparePlan, "first.n", "n", 1),
		strings.Replace(comparePlan, "current.n", "first.m", 1),
		strings.Replace(comparePlan, "compare", "all", 1),
		strings.Replace(comparePlan, "\"imports\"", "\"model\":\"x.j2l\",\"imports\"", 1),
	} {
		if _, err := LoadData([]byte(s), "."); err == nil {
			t.Fatal(s)
		}
	}
}
