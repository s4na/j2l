package framework

import (
	"fmt"
	"maps"
	"slices"

	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

// Guard is for applications that need to validate one operation before commit.
// Compile once at startup. Unbound operations and unknown observations fail closed.
type Guard struct{ bindings []Binding }

func NewGuard(imports []string, checks []Binding) (*Guard, error) {
	lib, err := kernel.Load(imports, libraries.Read)
	if err != nil {
		return nil, err
	}
	p := Plan{Checks: slices.Clone(checks)}
	if err = p.bind(lib); err != nil {
		return nil, err
	}
	return p.Guard()
}
func (p *Plan) Guard() (*Guard, error) {
	if p.Model != "" {
		return nil, fmt.Errorf("モデル用の計画です")
	}
	checks := slices.Clone(p.Checks)
	for i, b := range checks {
		if b.Scope != "" && !b.OptionalGroup {
			return nil, fmt.Errorf("%s は複数の記録を使うため Audit で検査してください", b.Property)
		}
		if b.contract == nil {
			return nil, fmt.Errorf("性質を読み込んでください")
		}
		checks[i].Args = maps.Clone(b.Args)
		checks[i].GroupBy = slices.Clone(b.GroupBy)
	}
	return &Guard{checks}, nil
}
func (g *Guard) Validate(row Observation) error {
	op, _ := row["operation"].(string)
	if !validOperation(op) {
		return fmt.Errorf("操作名が必要です")
	}
	matched := false
	for _, b := range g.bindings {
		if b.Operation != op && b.Operation != "*" {
			continue
		}
		if b.OptionalGroup {
			if _, ok := row[b.GroupBy[0]]; ok {
				return fmt.Errorf("%s は複数の記録を使うため Audit で検査してください", b.Property)
			}
			continue
		}
		matched = true
		issues, err := b.check(row)
		if err != nil {
			return fmt.Errorf("%s 未確認 %w", b.Property, err)
		}
		if len(issues) > 0 {
			return fmt.Errorf("%s %s違反 %s", b.Property, issues[0].Kind, issues[0].Location)
		}
	}
	if !matched {
		return fmt.Errorf("対応する性質がありません %s", op)
	}
	return nil
}

func (b Binding) check(row Observation) ([]kernel.Finding, error) {
	values := map[string]any{}
	for arg, path := range b.Args {
		values[arg] = lookup(row, path)
	}
	return b.contract.Check(values)
}
