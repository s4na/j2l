package framework

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/s4na/japanese2lean/internal/strictjson"
	"github.com/s4na/japanese2lean/kernel"
)

type Result struct {
	Operation string           `json:"operation"`
	Property  string           `json:"property,omitempty"`
	Status    string           `json:"status"`
	Baseline  int              `json:"baseline,omitempty"`
	Row       int              `json:"row,omitempty"`
	Reason    string           `json:"reason,omitempty"`
	Findings  []kernel.Finding `json:"findings,omitempty"`
}
type Report struct {
	Total   int            `json:"operations"`
	Bound   int            `json:"bound"`
	Checked int            `json:"checked"`
	Counts  map[string]int `json:"counts"`
	Results []Result       `json:"results"`
}

const (
	Confirmed = "実行確認"
	Planned   = "計画を確認"
	Unknown   = "未確認"
	Violation = "違反"
	Proved    = "モデル証明済み"
)

func (r *Report) OK() bool {
	return r.Total > 0 && r.Checked == r.Total && r.Counts[Violation] == 0 && r.Counts[Unknown] == 0
}
func (r *Report) add(item Result) {
	if r.Counts == nil {
		r.Counts = map[string]int{}
	}
	r.Counts[item.Status]++
	r.Results = append(r.Results, item)
}

type Observation map[string]any

func Observations(data []byte) ([]Observation, error) {
	var rows []Observation
	if err := strictjson.Decode(data, &rows); err != nil {
		return nil, err
	}
	for i, row := range rows {
		if name, _ := row["operation"].(string); !validOperation(name) {
			return nil, fmt.Errorf("%d件目に operation が必要です", i+1)
		}
	}
	return rows, nil
}

func lookup(row Observation, path string) any {
	var v any
	if s, ok := strings.CutPrefix(path, "="); ok {
		if strictjson.Decode([]byte(s), &v) != nil {
			return nil
		}
		return v
	}
	v = map[string]any(row)
	for _, part := range strings.Split(path, ".") {
		obj, ok := v.(map[string]any)
		if !ok {
			return nil
		}
		v = obj[part]
	}
	return v
}

// Audit covers the union of declared, discovered and observed operations.
// A successful observation never masks another missing or failing obligation.
func (p *Plan) Audit(rows []Observation, inventory []string, plan bool) (Report, error) {
	r := Report{}
	if p.Model != "" {
		return r, fmt.Errorf("実行記録には実装の計画を指定してください")
	}
	names := map[string]bool{}
	found := map[string]bool{}
	for _, op := range inventory {
		found[op] = true
	}
	for _, op := range append(append([]string{}, p.Operations...), inventory...) {
		if !validOperation(op) {
			return r, fmt.Errorf("操作名を確認してください")
		}
		names[op] = true
	}
	inScope := func(op string) bool {
		return len(p.Sources) == 0 || (found[op] && !strings.HasSuffix(op, "#?"))
	}
	byName := map[string][]int{}
	var timeline []int
	for i, row := range rows {
		op, _ := row["operation"].(string)
		if !validOperation(op) {
			return r, fmt.Errorf("操作名が不正です")
		}
		names[op] = true
		byName[op] = append(byName[op], i)
		if inScope(op) {
			timeline = append(timeline, i)
		}
	}

	// A wildcard adjacent binding describes one timeline across operation
	// names. Evaluate it once, while tracking coverage per operation below.
	var checks []Binding
	for _, b := range p.Checks {
		if b.Operation != "*" {
			names[b.Operation] = true
		}
		if b.spansOperations() && b.OptionalGroup && !b.groupPresent(rows, timeline) {
			continue
		}
		checks = append(checks, b)
	}
	var ordered []string
	for name := range names {
		ordered = append(ordered, name)
	}
	sort.Strings(ordered)
	if len(ordered) == 0 {
		r.add(Result{Operation: "*", Status: Unknown, Reason: "対象がありません"})
	}
	checked := map[string]bool{}
	for _, op := range ordered {
		r.Total++
		if !inScope(op) {
			r.add(Result{Operation: op, Status: Unknown, Reason: "ソースの定義と対応付けられません"})
			continue
		}
		for _, b := range checks {
			if b.Operation != op && b.Operation != "*" {
				continue
			}
			if !b.spansOperations() && b.OptionalGroup && !b.groupPresent(rows, byName[op]) {
				continue
			}
			checked[op] = true
			if len(byName[op]) == 0 {
				r.add(Result{Operation: op, Property: b.Property, Status: Unknown, Reason: "実行記録がありません"})
			} else if !b.spansOperations() {
				b.auditRows(&r, rows, byName[op], plan)
			}
		}
		if !checked[op] {
			r.add(Result{Operation: op, Status: Unknown, Reason: "対応する性質がありません"})
		}
	}
	for _, b := range checks {
		if b.spansOperations() {
			b.auditRows(&r, rows, timeline, plan)
		}
	}
	r.Bound = len(checked)
	for _, item := range r.Results {
		if item.Status == Violation || item.Status == Unknown {
			delete(checked, item.Operation)
		}
	}
	r.Checked = len(checked)
	return r, nil
}

func (b Binding) spansOperations() bool {
	return b.Operation == "*" && b.Scope == ScopeAdjacent
}

// An optional comparison applies to the entire sequence if any row has
// the key, including an explicit null. A skipped comparison never counts as
// a successful binding: other checks must still cover this operation.
func (b Binding) groupPresent(rows []Observation, indices []int) bool {
	for _, i := range indices {
		if _, exists := rows[i][b.GroupBy[0]]; exists {
			return true
		}
	}
	return false
}

// Missing keys are never merged into a default group. A length prefix keeps
// tuples distinct even when values contain separators or control characters.
func (b Binding) groupKey(row Observation) (string, error) {
	var key strings.Builder
	for _, path := range b.GroupBy {
		value, ok := lookup(row, path).(string)
		if !ok || !validName(value) || !utf8.ValidString(value) {
			return "", fmt.Errorf("groupBy の %s は文字列で指定してください。空欄と前後の空白は使えません", path)
		}
		key.WriteString(strconv.Itoa(len(value)))
		key.WriteByte(':')
		key.WriteString(value)
	}
	return key.String(), nil
}

func (b Binding) auditRows(r *Report, rows []Observation, indices []int, plan bool) {
	type group struct{ first, last int }
	byKey := map[string]*group{}
	var ordered []*group
	for _, i := range indices {
		row := rows[i]
		item := Result{Operation: row["operation"].(string), Property: b.Property, Row: i + 1, Status: Confirmed}
		if plan {
			item.Status = Planned
		}
		if b.Scope != "" {
			key, err := b.groupKey(row)
			if err != nil {
				item.Status, item.Reason = Unknown, err.Error()
				r.add(item)
				continue
			}
			g := byKey[key]
			if g == nil {
				g = &group{first: i, last: i}
				byKey[key] = g
				ordered = append(ordered, g)
				if !b.IncludeFirst {
					continue
				}
			}
			base := g.first
			if b.Scope == ScopeAdjacent {
				base = g.last
			}
			g.last = i
			if base != i {
				item.Baseline = base + 1
			}
			row = Observation{b.baselineName(): map[string]any(rows[base]), "current": map[string]any(row)}
		}
		issues, err := b.check(row)
		if len(issues) > 0 {
			item.Status = Violation
			item.Findings = issues
		} else if err != nil {
			item.Status = Unknown
			item.Reason = err.Error()
		}
		r.add(item)
	}
	for _, g := range ordered {
		if !b.IncludeFirst && g.first == g.last {
			op := rows[g.first]["operation"].(string)
			r.add(Result{Operation: op, Property: b.Property, Row: g.first + 1, Status: Unknown, Reason: "比較には同じグループの記録が2件以上必要です"})
		}
	}
}
