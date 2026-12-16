package kernel

import (
	"go/ast"
	"go/token"
	"maps"
	"math/big"
	"strconv"
	"strings"
)

func (c *compiler) numeric(t string) bool { return t == "整数" || c.schema.aliases[t] == "単位" }
func (c *compiler) expr(x ast.Expr, env map[string]*node) *node {
	c.cost++
	if c.cost > 4096 {
		fail("%s 定義の展開が大きすぎます", c.loc)
	}
	switch v := x.(type) {
	case *ast.ParenExpr:
		return c.expr(v.X, env)
	case *ast.Ident:
		if n := env[v.Name]; n != nil {
			return n
		}
		if v.Name == "true" || v.Name == "false" {
			return &node{op: "literal", typ: "真偽値", value: v.Name == "true"}
		}
		fail("%s 未定義の名前 %s", c.loc, v.Name)
	case *ast.BasicLit:
		if v.Kind == token.STRING {
			s, e := strconv.Unquote(v.Value)
			if e == nil {
				return &node{op: "literal", typ: "文字列", value: s}
			}
		}
		if v.Kind == token.INT {
			z, ok := new(big.Int).SetString(v.Value, 10)
			if ok {
				return &node{op: "literal", typ: "整数", value: z}
			}
		}
	case *ast.SelectorExpr:
		if id, ok := v.X.(*ast.Ident); ok && env[id.Name] == nil && c.schema.enums[id.Name][v.Sel.Name] {
			return &node{op: "literal", typ: id.Name, value: v.Sel.Name}
		}
		a := c.expr(v.X, env)
		for _, f := range c.schema.records[a.typ] {
			if f.Name == v.Sel.Name {
				return &node{op: "field", name: f.Name, typ: f.Type, args: []*node{a}}
			}
		}
	case *ast.CallExpr:
		return c.call(v, env, nil)
	case *ast.UnaryExpr:
		a := c.expr(v.X, env)
		if v.Op == token.NOT && a.typ == "真偽値" {
			return operation("!", "真偽値", a)
		}
		if v.Op == token.SUB && c.numeric(a.typ) {
			return operation("neg", a.typ, a)
		}
	case *ast.BinaryExpr:
		a, b := c.expr(v.X, env), c.expr(v.Y, env)
		a, b = c.matchUnits(a, b)
		if a.typ != b.typ {
			fail("%s 型が一致しません %s と %s", c.loc, a.typ, b.typ)
		}
		op := v.Op.String()
		switch op {
		case "==", "!=":
			return operation(op, "真偽値", a, b)
		case "+", "-":
			if c.numeric(a.typ) {
				return operation(op, a.typ, a, b)
			}
		case "<", "<=", ">", ">=":
			if c.numeric(a.typ) {
				return operation(op, "真偽値", a, b)
			}
		case "&&", "||":
			if a.typ == "真偽値" {
				return operation(op, "真偽値", a, b)
			}
		}
	}
	fail("%s 使えない式または型です", c.loc)
	return nil
}

// A decimal literal can take the unit of its counterpart.
func (c *compiler) matchUnits(a, b *node) (*node, *node) {
	if a.typ != b.typ && c.numeric(a.typ) && c.numeric(b.typ) {
		if a.op == "literal" && a.typ == "整数" {
			copy := *a
			copy.typ = b.typ
			a = &copy
		} else if b.op == "literal" && b.typ == "整数" {
			copy := *b
			copy.typ = a.typ
			b = &copy
		}
	}
	return a, b
}
func operation(op, t string, args ...*node) *node { return &node{op: op, typ: t, args: args} }
func (c *compiler) call(v *ast.CallExpr, env map[string]*node, out *Contract) *node {
	if v.Ellipsis.IsValid() {
		fail("%s 引数の展開は使えません", c.loc)
	}
	name := ""
	switch f := v.Fun.(type) {
	case *ast.Ident:
		name = f.Name
	case *ast.SelectorExpr:
		if id, ok := f.X.(*ast.Ident); ok {
			name = id.Name + "." + f.Sel.Name
		}
	}
	if out == nil && len(v.Args) == 3 && (name == "すべて" || name == "存在" || name == "合計" || name == "一意") {
		coll := c.expr(v.Args[0], env)
		k, t := inner(coll.typ)
		id, ok := v.Args[1].(*ast.Ident)
		if (k != "列" && k != "集合") || !ok || !ident(id.Name) || env[id.Name] != nil {
			fail("%s 集合か列と、新しい変数名が必要です", c.loc)
		}
		it := &node{op: "bound", typ: t}
		child := maps.Clone(env)
		child[id.Name] = it
		body := c.expr(v.Args[2], child)
		if name == "合計" && c.numeric(body.typ) {
			return operation(name, body.typ, coll, it, body)
		}
		if name == "一意" || body.typ == "真偽値" && name != "合計" {
			return operation(name, "真偽値", coll, it, body)
		}
		fail("%s %s の式の型が違います", c.loc, name)
	}
	var args []*node
	for _, x := range v.Args {
		args = append(args, c.expr(x, env))
	}
	if out == nil && len(args) > 0 {
		a := args[0]
		k, t := inner(a.typ)
		switch name {
		case "キー一覧":
			if k == "写像" && len(args) == 1 {
				return operation(name, "列[文字列]", args...)
			}
		case "件数":
			if k != "" && len(args) == 1 {
				return operation(name, "整数", args...)
			}
		case "含む":
			if (k == "列" || k == "集合") && len(args) == 2 && args[1].typ == t {
				return operation(name, "真偽値", args...)
			}
		case "値", "キーあり":
			if k == "写像" && len(args) == 2 && args[1].typ == "文字列" {
				if name == "キーあり" {
					t = "真偽値"
				}
				return operation(name, t, args...)
			}
		case "ならば":
			if len(args) == 2 && a.typ == "真偽値" && args[1].typ == "真偽値" {
				return operation(name, "真偽値", args...)
			}
		case "選択":
			if len(args) == 3 {
				args[1], args[2] = c.matchUnits(args[1], args[2])
			}
			if len(args) == 3 && a.typ == "真偽値" && args[1].typ == args[2].typ {
				return operation(name, args[1].typ, args...)
			}
		}
	}
	if !strings.Contains(name, ".") {
		name = c.module + "." + name
	}
	d := c.schema.defs[name]
	if d == nil {
		fail("%s 未定義の関数・性質または引数の誤り %s", c.loc, name)
	}
	return c.expand(d, args, out)
}
