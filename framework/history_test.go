package framework_test

import (
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/profiles"
)

type row = framework.Observation

func audit(t *testing.T, name string, rows ...row) framework.Report {
	t.Helper()
	p, err := profiles.Load("std:" + name)
	if err != nil {
		t.Fatal(err)
	}
	report, err := p.Audit(rows, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	return report
}

func requireStatus(t *testing.T, r framework.Report, status string) {
	t.Helper()
	if r.OK() != (status == framework.Confirmed) || r.Counts[status] == 0 {
		t.Fatalf("expected %s, got %+v", status, r)
	}
}

func update(stream string, step, before, after int) row {
	return row{"operation": "write", "stream": stream, "step": step, "success": true,
		"before": map[string]any{"v": before}, "after": map[string]any{"v": after}, "expected": map[string]any{"v": after}}
}

func TestHistoryInterleaved(t *testing.T) {
	rows := []row{
		update("a", 1, 0, 1), update("b", 7, 10, 11), update("a", 2, 1, 2),
		update("b", 8, 11, 12), update("a", 3, 2, 3),
	}
	requireStatus(t, audit(t, "history", rows...), framework.Confirmed)
	// Both transactions are locally correct, but a write vanished between them.
	rows[4] = update("a", 3, 1, 2)
	report := audit(t, "history", rows...)
	requireStatus(t, report, framework.Violation)
	for _, r := range report.Results {
		if r.Status == framework.Violation && r.Baseline == 3 && r.Row == 5 {
			return
		}
	}
	t.Fatal("missing original observation indices", report)
}

func transition(op, stream string, step, before, after int) row {
	r := update(stream, step, before, after)
	r["operation"] = op
	return r
}

func TestHistoryAcrossOperations(t *testing.T) {
	rows := []row{
		transition("完了する", "a", 1, 0, 1),
		transition("再開する", "b", 1, 1, 0),
		transition("再開する", "a", 2, 1, 0),
		transition("完了する", "b", 2, 0, 1),
		transition("完了する", "a", 3, 0, 1),
	}
	r := audit(t, "history", rows...)
	requireStatus(t, r, framework.Confirmed)
	if r.Total != 2 || r.Bound != 2 || r.Checked != 2 || r.Counts[framework.Confirmed] != 8 {
		t.Fatal(r)
	}
	rows[2]["before"] = map[string]any{"v": 0}
	r = audit(t, "history", rows...)
	requireStatus(t, r, framework.Violation)
	if r.Bound != 2 || r.Checked != 1 || r.Counts[framework.Violation] != 1 {
		t.Fatal(r)
	}
	for _, item := range r.Results {
		if item.Status == framework.Violation && (item.Operation != "再開する" || item.Baseline != 1 || item.Row != 3) {
			t.Fatal(item)
		}
	}
	delete(rows[2], "stream")
	r = audit(t, "history", rows...)
	requireStatus(t, r, framework.Unknown)
	if r.Checked != 0 || r.Counts[framework.Violation] != 1 {
		t.Fatal(r)
	}
}

func TestHistoryCoverageAcrossOperations(t *testing.T) {
	p, err := profiles.Load("std:history")
	if err != nil {
		t.Fatal(err)
	}
	rows := []row{transition("close", "a", 1, 0, 1), transition("open", "a", 2, 1, 0)}
	check := func(inventory []string, total, bound, checked int) {
		t.Helper()
		report, err := p.Audit(rows, inventory, false)
		if err != nil || report.Total != total || report.Bound != bound || report.Checked != checked || report.OK() != (checked == total) {
			t.Fatal(report, err)
		}
	}
	check(nil, 2, 2, 2)
	p.Operations = []string{"archive"}
	check(nil, 3, 3, 2)
	p.Operations = nil
	p.Sources = []string{"app.go"}
	check([]string{"close", "open"}, 2, 2, 2)
	check([]string{"close", "open", "archive"}, 3, 3, 2)
	// An operation not listed in the inventory cannot complete another's history.
	check([]string{"close"}, 2, 1, 0)
}

func TestHistoryMissingAndRollback(t *testing.T) {
	one := update("a", 1, 0, 1)
	for _, step := range []int{0, 1, 3} {
		requireStatus(t, audit(t, "history", one, update("a", step, 1, 2)), framework.Violation)
	}
	two := update("a", 2, 1, 2)
	requireStatus(t, audit(t, "history", one, two, update("b", 1, 0, 1)), framework.Unknown)
	two["success"] = false
	requireStatus(t, audit(t, "history", one, two), framework.Violation)
	two["after"] = two["before"]
	requireStatus(t, audit(t, "history", one, two), framework.Confirmed)
	two["expected"] = map[string]any{}
	requireStatus(t, audit(t, "history", one, two), framework.Violation)
	empty := map[string]any{}
	requireStatus(t, audit(t, "atomicity", row{"operation": "x", "before": empty, "after": empty, "expected": empty, "success": false}), framework.Violation)
}

func delivery(stream, id, result string) row {
	return row{"operation": "edit", "stream": stream, "requestId": id, "input": "input", "result": result, "commits": 1}
}

func TestRedeliveryCompositeKeys(t *testing.T) {
	// Tuples sharing a prefix must not collapse to the same stream.
	a := delivery("org:1", "a", "first")
	b := delivery("org", "1:a", "second")
	c := delivery("org:1", "b", "third")
	d := delivery("org:1", "a", "other-operation")
	d["operation"] = "archive"
	requireStatus(t, audit(t, "redelivery", a, b, c, d, a), framework.Confirmed)
	for k, v := range map[string]any{"input": "changed", "result": "changed", "commits": 2} {
		changed := delivery("org:1", "a", "first")
		changed[k] = v
		requireStatus(t, audit(t, "redelivery", a, b, c, d, changed), framework.Violation)
	}
	for _, bad := range []any{"", " ", nil, 17, []any{}, " trailing "} {
		changed := delivery("org:1", "a", "first")
		changed["requestId"] = bad
		requireStatus(t, audit(t, "redelivery", a, b, c, d, changed), framework.Unknown)
	}
}

func TestRedeliverySingletonNeedsCompleteEvidence(t *testing.T) {
	r := delivery("org", "a", "one")
	single := audit(t, "redelivery", r)
	requireStatus(t, single, framework.Confirmed)
	if len(single.Results) != 1 || single.Results[0].Baseline != 0 {
		t.Fatal(single)
	}
	r["commits"] = 2
	requireStatus(t, audit(t, "redelivery", r), framework.Violation)
	for _, key := range []string{"stream", "requestId", "input", "result", "commits"} {
		r := delivery("org", "a", "one")
		delete(r, key)
		requireStatus(t, audit(t, "redelivery", r), framework.Unknown)
	}
}

func TestRetryWithAndWithoutRequestID(t *testing.T) {
	a := row{"operation": "edit", "first": 2, "retry": 2, "commits": 1}
	b := row{"operation": "edit", "first": 5, "retry": 5, "commits": 1}
	legacy := audit(t, "retry", a, b)
	requireStatus(t, legacy, framework.Confirmed)
	if len(legacy.Results) != 2 {
		t.Fatal(legacy)
	}
	p, err := profiles.Load("std:retry")
	if err != nil {
		t.Fatal(err)
	}
	guard, err := p.Guard()
	if err != nil {
		t.Fatal(err)
	}
	if err = guard.Validate(a); err != nil {
		t.Fatal(err)
	}
	a["requestId"] = "a"
	if guard.Validate(a) == nil {
		t.Fatal("guard cannot prove history")
	}
	requireStatus(t, audit(t, "retry", a, b), framework.Unknown)
	b["requestId"] = "b"
	requireStatus(t, audit(t, "retry", a, b), framework.Confirmed)
	b["requestId"] = "a"
	requireStatus(t, audit(t, "retry", a, b), framework.Violation)
	b["requestId"] = nil
	requireStatus(t, audit(t, "retry", b), framework.Unknown)
}

func TestInvalidGroupBindings(t *testing.T) {
	const spec = `{"imports":["std:stdlib/base"],"checks":[{"operation":"*","property":"基本.不変","args":{"変更前":"first.x","変更後":"current.x"},FIELD}]}`
	for _, entry := range []string{
		`"scope":"compare","groupBy":[]`,
		`"scope":"compare","groupBy":["a","a"]`,
		`"scope":"compare","groupBy":["a..b"]`,
		`"scope":"compare","groupBy":["=1"]`,
		`"scope":"compare","optionalGroup":true`,
		`"scope":"compare","optionalGroup":true,"groupBy":["a.b"]`,
		`"scope":"adjacent"`, // expects previous, not first
		`"groupBy":["r"]`,
		`"includeFirst":true`,
	} {
		if _, err := framework.LoadData([]byte(strings.Replace(spec, "FIELD", entry, 1)), "."); err == nil {
			t.Error("accepted", entry)
		}
	}
}

func TestSkippedComparisonCannotConfirmAnOperation(t *testing.T) {
	const plan = `{"imports":["std:stdlib/base"],"checks":[
  {"operation":"*","property":"基本.不変","scope":"compare","groupBy":["id"],"optionalGroup":true,
   "args":{"変更前":"first.value","変更後":"current.value"}}
 ]}`
	p, err := framework.LoadData([]byte(plan), ".")
	if err != nil {
		t.Fatal(err)
	}
	r, err := p.Audit([]row{{"operation": "edit", "value": 1}}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	requireStatus(t, r, framework.Unknown)
}
