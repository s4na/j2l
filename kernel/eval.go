package kernel

import (
	"encoding/json"
	"fmt"
	"math/big"
	"sort"
	"strings"
)

// Observations are decoded with json.Decoder.UseNumber. Missing or ill-typed
// evidence never defaults to zero, false or the empty set.
func canonical(v any) string {
	data, err := json.Marshal(v)
	if err != nil {
		fail("値を比較できません")
	}
	return string(data)
}
func (s *Schema) convert(t string, x any) any {
	if x == nil {
		return nil
	}
	switch {
	case t == "整数" || s.aliases[t] == "単位":
		if i, ok := x.(int); ok {
			return big.NewInt(int64(i))
		}
		if i, ok := x.(int64); ok {
			return big.NewInt(i)
		}
		n, ok := x.(json.Number)
		if ok {
			if z, ok := new(big.Int).SetString(n.String(), 10); ok {
				return z
			}
		}
	case t == "文字列" || s.aliases[t] == "識別子" || s.enums[t] != nil:
		if v, ok := x.(string); ok && (s.enums[t] == nil || s.enums[t][v]) && (s.aliases[t] != "識別子" || strings.TrimSpace(v) != "") {
			return v
		}
	case t == "真偽値":
		if v, ok := x.(bool); ok {
			return v
		}
	case s.records[t] != nil:
		if obj, ok := x.(map[string]any); ok {
			out := map[string]any{}
			for _, f := range s.records[t] {
				v := s.convert(f.Type, obj[f.Name])
				if v == nil {
					return nil
				}
				out[f.Name] = v
			}
			return out
		}
	default:
		k, element := inner(t)
		if k == "写像" {
			if m, ok := x.(map[string]any); ok {
				out := map[string]any{}
				for key, val := range m {
					v := s.convert(element, val)
					if v == nil {
						return nil
					}
					out[key] = v
				}
				return out
			}
		} else if list, ok := x.([]any); ok {
			out := make([]any, len(list))
			seen := map[string]bool{}
			for i, val := range list {
				v := s.convert(element, val)
				if v == nil {
					return nil
				}
				if k == "集合" {
					key := canonical(v)
					if seen[key] {
						return nil
					}
					seen[key] = true
				}
				out[i] = v
			}
			if k == "集合" {
				sort.Slice(out, func(i, j int) bool { return canonical(out[i]) < canonical(out[j]) })
			}
			return out
		}
	}
	return nil
}

type evaluation struct {
	vars  map[string]any
	bound map[*node]any
	fuel  int
}

func (e *evaluation) eval(n *node) any {
	e.fuel--
	if e.fuel < 0 {
		fail("計算量の上限を超えました")
	}
	switch n.op {
	case "literal":
		return n.value
	case "var":
		return e.vars[n.name]
	case "bound":
		return e.bound[n]
	}
	a := e.eval(n.args[0])
	switch n.op {
	case "field":
		return a.(map[string]any)[n.name]
	case "!":
		return !a.(bool)
	case "neg":
		return new(big.Int).Neg(a.(*big.Int))
	case "キー一覧":
		m := a.(map[string]any)
		keys := make([]any, 0, len(m))
		for key := range m {
			keys = append(keys, key)
		}
		sort.Slice(keys, func(i, j int) bool { return keys[i].(string) < keys[j].(string) })
		return keys
	case "件数":
		if m, ok := a.(map[string]any); ok {
			return big.NewInt(int64(len(m)))
		}
		return big.NewInt(int64(len(a.([]any))))
	case "すべて", "存在", "合計", "一意":
		sum := new(big.Int)
		seen := map[string]bool{}
		for _, item := range a.([]any) {
			e.bound[n.args[1]] = item
			b := e.eval(n.args[2])
			switch n.op {
			case "すべて":
				if !b.(bool) {
					return false
				}
			case "存在":
				if b.(bool) {
					return true
				}
			case "一意":
				key := canonical(b)
				if seen[key] {
					return false
				}
				seen[key] = true
			case "合計":
				sum.Add(sum, b.(*big.Int))
			}
		}
		if n.op == "合計" {
			return sum
		}
		return n.op != "存在"
	case "&&":
		return a.(bool) && e.eval(n.args[1]).(bool)
	case "||":
		return a.(bool) || e.eval(n.args[1]).(bool)
	case "ならば":
		return !a.(bool) || e.eval(n.args[1]).(bool)
	case "選択":
		if a.(bool) {
			return e.eval(n.args[1])
		}
		return e.eval(n.args[2])
	}
	b := e.eval(n.args[1])
	switch n.op {
	case "==":
		return canonical(a) == canonical(b)
	case "!=":
		return canonical(a) != canonical(b)
	case "含む":
		key := canonical(b)
		for _, v := range a.([]any) {
			if canonical(v) == key {
				return true
			}
		}
		return false
	case "値", "キーあり":
		v, ok := a.(map[string]any)[b.(string)]
		if n.op == "キーあり" {
			return ok
		}
		if !ok {
			fail("写像にキーがありません")
		}
		return v
	case "+":
		return new(big.Int).Add(a.(*big.Int), b.(*big.Int))
	case "-":
		return new(big.Int).Sub(a.(*big.Int), b.(*big.Int))
	}
	cmp := a.(*big.Int).Cmp(b.(*big.Int))
	switch n.op {
	case "<":
		return cmp < 0
	case ">":
		return cmp > 0
	case "<=":
		return cmp <= 0
	case ">=":
		return cmp >= 0
	}
	panic("unhandled operation")
}

type Finding struct {
	Kind       string `json:"kind"`
	Location   string `json:"location"`
	Expression string `json:"expression"`
}

func (c *Contract) Check(values map[string]any) (issues []Finding, err error) {
	defer catch(&err)
	e := evaluation{map[string]any{}, map[*node]any{}, 100000}
	var missing []string
	for _, p := range c.Params {
		v := c.schema.convert(p.Type, values[p.Name])
		if v == nil {
			missing = append(missing, p.Name+"("+p.Type+")")
		}
		e.vars[p.Name] = v
	}
	if len(missing) > 0 {
		return nil, fmt.Errorf("未確定・欠落・型不一致 %s", strings.Join(missing, ", "))
	}
	// Assumptions are obligations of the caller. Do not grant the guarantees
	// when a precondition was not met.
	for _, kind := range []string{"前提", "保証"} {
		for _, r := range c.Rules {
			if r.Kind == kind && !e.eval(r.expr).(bool) {
				issues = append(issues, Finding{kind, r.Location, r.Text})
			}
		}
		if len(issues) > 0 {
			break
		}
	}
	return issues, nil
}
