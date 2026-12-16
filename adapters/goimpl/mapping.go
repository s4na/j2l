package goimpl

import (
	"context"
	"fmt"
	"go/ast"
	"strings"
)

// Mapping links one DSL action and its inputs to a package function.
type Mapping struct {
	Action   string    `json:"action"`
	Function string    `json:"function"`
	Inputs   []Binding `json:"inputs"`
}

type Binding struct {
	Input     string `json:"input"`
	Parameter string `json:"parameter"`
}

// CheckMapped matches names in the source before calling fn in parameter order.
func CheckMapped(ctx context.Context, binary, spec string, mapping Mapping, fn any) (int, error) {
	return check(ctx, binary, spec, mapping.Action, fn, &mapping)
}

// Return the DSL index for each parameter. Consume each binding exactly once.
func (m Mapping) order(d *ast.FuncDecl, s suite) ([]int, error) {
	if strings.TrimSpace(m.Action) == "" || m.Function != d.Name.Name {
		return nil, fmt.Errorf("操作 %q の対応先 %q と関数 %q が一致しません", m.Action, m.Function, d.Name.Name)
	}
	byInput := map[string]int{}
	for i, x := range s.Inputs {
		byInput[x.Name] = i
	}
	byParam := map[string]int{}
	for _, b := range m.Inputs {
		i, ok := byInput[b.Input]
		if !ok || b.Input == "" {
			return nil, fmt.Errorf("未知または重複した入力 %q", b.Input)
		}
		if _, dup := byParam[b.Parameter]; dup || b.Parameter == "" || b.Parameter == "_" {
			return nil, fmt.Errorf("無効または重複した引数 %q", b.Parameter)
		}
		byParam[b.Parameter] = i
		delete(byInput, b.Input)
	}
	var order []int
	for _, field := range d.Type.Params.List {
		for _, p := range field.Names {
			i, ok := byParam[p.Name]
			if !ok {
				return nil, fmt.Errorf("%s の引数 %q に対応する入力がありません", m.Function, p.Name)
			}
			order = append(order, i)
			delete(byParam, p.Name)
		}
	}
	if len(order) != len(s.Inputs) || len(byParam) != 0 {
		return nil, fmt.Errorf("%s の入力と名前付き引数をすべて対応づけてください", m.Function)
	}
	return order, nil
}
