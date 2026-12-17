// Package goimpl compares a running Go function with cases computed by j2l.
package goimpl

import (
	"context"
	"encoding/json"
	"fmt"
	"go/ast"
	"go/constant"
	"go/parser"
	"go/token"
	"go/types"
	"os/exec"
	"reflect"
	"runtime"
	"strconv"
	"strings"
)

type suite struct {
	Version int
	Action  string
	Inputs  []struct{ Name, Kind string }
	Cases   []struct {
		Args     []string
		Expected string
	}
}

func declaration(fs *token.FileSet, fn reflect.Value) (*ast.FuncDecl, error) {
	f := runtime.FuncForPC(fn.Pointer())
	if f == nil {
		return nil, fmt.Errorf("関数の情報がありません")
	}
	path, _ := f.FileLine(f.Entry())

	file, err := parser.ParseFile(fs, path, nil, 0)
	if err != nil {
		return nil, err
	}

	for _, decl := range file.Decls {
		d, ok := decl.(*ast.FuncDecl)
		if ok && d.Body != nil && d.Recv == nil && strings.HasSuffix(f.Name(), "."+d.Name.Name) {
			return d, nil
		}
	}

	return nil, fmt.Errorf("ソースがある名前付きのパッケージ関数を指定してください")
}

func boundaries(fs *token.FileSet, body *ast.BlockStmt) []string {
	var hints []string
	ast.Inspect(body, func(n ast.Node) bool {
		b, ok := n.(*ast.BinaryExpr)
		if !ok {
			return true
		}
		switch b.Op {
		case token.EQL, token.NEQ, token.LSS, token.LEQ, token.GTR, token.GEQ:
			for _, expr := range []ast.Expr{b.X, b.Y} {
				info := &types.Info{Types: make(map[ast.Expr]types.TypeAndValue)}
				if types.CheckExpr(fs, nil, token.NoPos, expr, info) == nil {
					if v := info.Types[expr].Value; v != nil && v.Kind() == constant.Int {
						hints = append(hints, v.ExactString())
					}
				}
			}
		}
		return true
	})
	return hints
}

// Check calls fn in DSL input order. It returns the count of matching cases
// before the first error. A successful run is not a universal proof.
func Check(ctx context.Context, binary, spec, action string, fn any) (int, error) {
	return check(ctx, binary, spec, action, fn, nil)
}

func check(ctx context.Context, binary, spec, action string, fn any, m *Mapping) (int, error) {
	v := reflect.ValueOf(fn)
	if v.Kind() != reflect.Func || v.IsNil() || v.Type().IsVariadic() || v.Type().NumOut() != 1 || v.Type().Out(0).Kind() != reflect.Int64 {
		return 0, fmt.Errorf("戻り値が int64 の関数を指定してください")
	}
	fs := token.NewFileSet()
	d, err := declaration(fs, v)
	if err != nil {
		return 0, err
	}
	hints := boundaries(fs, d.Body)
	cmd := exec.CommandContext(ctx, binary, append([]string{"cases", spec, action}, hints...)...)
	data, err := cmd.Output()
	if err != nil {
		if e, ok := err.(*exec.ExitError); ok {
			return 0, fmt.Errorf("j2l: %w %s", err, e.Stderr)
		}
		return 0, err
	}
	var s suite
	if err = json.Unmarshal(data, &s); err != nil {
		return 0, err
	}
	if s.Version != 1 || s.Action != action || len(s.Cases) == 0 || len(s.Inputs) != v.Type().NumIn() {
		return 0, fmt.Errorf("ケース形式、件数または引数の数が不正です")
	}
	order := make([]int, len(s.Inputs))
	for i := range order {
		order[i] = i
	}
	if m != nil {
		order, err = m.order(d, s)
		if err != nil {
			return 0, err
		}
	}
	args := make([]reflect.Value, len(s.Inputs))
	for i, idx := range order {
		x := s.Inputs[idx]
		t := v.Type().In(i)
		if !(x.Kind == "bool" && t.Kind() == reflect.Bool || x.Kind == "int" && t.Kind() == reflect.Int64) {
			return 0, fmt.Errorf("%s の引数型が一致しません", x.Name)
		}
		args[i] = reflect.New(t).Elem()
	}
	for i, row := range s.Cases {
		if err := ctx.Err(); err != nil {
			return i, err
		}
		if len(row.Args) != len(args) {
			return i, fmt.Errorf("引数の数が不正です")
		}
		for j, idx := range order {
			raw := row.Args[idx]
			n, err := strconv.ParseInt(raw, 10, 64)
			if err != nil {
				return i, err
			}
			if args[j].Kind() == reflect.Bool {
				if n != 0 && n != 1 {
					return i, fmt.Errorf("真偽値が不正です")
				}
				args[j].SetBool(n == 1)
			} else {
				args[j].SetInt(n)
			}
		}
		want, err := strconv.ParseInt(row.Expected, 10, 64)
		if err != nil {
			return i, err
		}
		if got := v.Call(args)[0].Int(); got != want {
			return i, fmt.Errorf("%s %v: 期待値 %d、実測値 %d", action, row.Args, want, got)
		}
	}
	return len(s.Cases), nil
}
