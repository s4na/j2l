package framework

import (
	"fmt"
	"sort"
	"strings"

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
	byName := map[string][]int{}
	for i, row := range rows {
		op, _ := row["operation"].(string)
		if !validOperation(op) {
			return r, fmt.Errorf("操作名が不正です")
		}
		names[op] = true
		byName[op] = append(byName[op], i)
	}

	for _, b := range p.Checks {
		if b.Operation != "*" {
			names[b.Operation] = true
		}
	}
	var ordered []string
	for name := range names {
		ordered = append(ordered, name)
	}
	sort.Strings(ordered)
	if len(ordered) == 0 {
		r.add(Result{Operation: "*", Status: Unknown, Reason: "対象がありません"})
	}
	for _, op := range ordered {
		r.Total++
		if len(p.Sources) > 0 && (!found[op] || strings.HasSuffix(op, "#?")) {
			r.add(Result{Operation: op, Status: Unknown, Reason: "ソースの定義と対応付けられません"})
			continue
		}
		bound, passed := false, true
		for _, b := range p.Checks {
			if b.Operation != op && b.Operation != "*" {
				continue
			}
			bound = true
			if len(byName[op]) == 0 {
				r.add(Result{Operation: op, Property: b.Property, Status: Unknown, Reason: "実行記録がありません"})
				passed = false
				continue
			}
			indices := byName[op]
			if b.Scope == ScopeCompare {
				if len(indices) < 2 {
					r.add(Result{Operation: op, Property: b.Property, Status: Unknown, Reason: "同じ操作の記録が2件以上必要です"})
					passed = false
					continue
				}
				indices = indices[1:]
			}
			for _, i := range indices {
				item := Result{Operation: op, Property: b.Property, Row: i + 1, Status: Confirmed}
				if plan {
					item.Status = Planned
				}
				row := rows[i]
				if b.Scope == ScopeCompare {
					first := byName[op][0]
					item.Baseline = first + 1
					row = Observation{"first": map[string]any(rows[first]), "current": map[string]any(rows[i])}
				}
				issues, err := b.check(row)
				if len(issues) > 0 {
					item.Status = Violation
					item.Findings = issues
					passed = false
				} else if err != nil {
					item.Status = Unknown
					item.Reason = err.Error()
					passed = false
				}
				r.add(item)
			}
		}
		if !bound {
			r.add(Result{Operation: op, Status: Unknown, Reason: "対応する性質がありません"})
			continue
		}
		r.Bound++
		if passed {
			r.Checked++
		}
	}
	return r, nil
}
