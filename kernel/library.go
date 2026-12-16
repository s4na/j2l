// Package kernel compiles pure, acyclic contract definitions. It does not load
// application code or interpret Go programs. The parser is used for expressions only.
package kernel

import (
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"regexp"
	"strings"
	"unicode/utf8"
)

type Field struct{ Name, Type string }
type clause struct{ tag, text, location string }
type definition struct {
	name, result  string
	conceptSource string
	params        []Field
	body          []clause
}
type Schema struct {
	defs    map[string]*definition
	records map[string][]Field
	enums   map[string]map[string]bool
	aliases map[string]string
}
type Rule struct {
	Kind, Location, Text string
	expr                 *node
}
type Contract struct {
	Name string
	// ConceptSource is the canonical file ID for a 概念 declaration.
	// Imported concepts can be applied without requiring their own observations.
	ConceptSource string
	Params        []Field
	Rules         []Rule
	schema        *Schema
}
type Library map[string]*Contract

// The loader resolves relative imports and returns a canonical name and source.
type Loader func(from, path string) (string, string, error)
type diagnostic string

func fail(format string, args ...any) { panic(diagnostic(fmt.Sprintf(format, args...))) }
func catch(err *error) {
	if p := recover(); p != nil {
		if msg, ok := p.(diagnostic); ok {
			*err = fmt.Errorf("%s", msg)
		} else {
			panic(p)
		}
	}
}

var signature = regexp.MustCompile(`^([^( ]+)\(([^()]*)\)$`)

func ident(name string) bool {
	return token.IsIdentifier(name) && name != "_" && name != "true" && name != "false"
}
func fields(text, loc string) []Field {
	var out []Field
	seen := map[string]bool{}
	for _, part := range strings.Split(text, ",") {
		f := strings.Fields(part)
		if len(f) != 2 || !ident(f[0]) || seen[f[0]] {
			fail("%s 引数・項目の指定が不正です %s", loc, part)
		}
		seen[f[0]] = true
		out = append(out, Field{f[0], f[1]})
	}
	return out
}

func Load(paths []string, read Loader) (lib Library, err error) {
	defer catch(&err)
	s := &Schema{map[string]*definition{}, map[string][]Field{}, map[string]map[string]bool{}, map[string]string{}}
	visiting, done := map[string]bool{}, map[string]bool{}
	var order []*definition
	var load func(string, string)
	load = func(from, path string) {
		id, src, e := read(from, path)
		if e != nil {
			fail("%s 読込 %s %v", from, path, e)
		}
		if visiting[id] {
			fail("%s 循環参照です", id)
		}
		if done[id] {
			return
		}
		if len(visiting) >= 64 || !utf8.ValidString(src) {
			fail("%s 読み込みの深さか文字コードを確認してください", id)
		}
		visiting[id] = true
		var d *definition
		module := ""
		count := 0
		for i, line := range strings.Split(src, "\n") {
			line = strings.TrimSpace(line)
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			loc := fmt.Sprintf("%s:%d", id, i+1)
			tag, text, ok := strings.Cut(line, " ")
			text = strings.TrimSpace(text)
			if !ok || text == "" {
				fail("%s 宣言を確認してください", loc)
			}
			if module == "" {
				if tag != "ライブラリ" || !ident(text) {
					fail("%s ライブラリ名が必要です", loc)
				}
				module = text
				continue
			}
			switch tag {
			case "読込":
				load(id, text)
				d = nil
			case "列挙", "型", "識別子", "単位":
				d = nil
				f := strings.Fields(text)
				name := f[0]
				if !ident(name) || s.valid(name) {
					fail("%s 型名が重複または不正です %s", loc, name)
				}
				switch tag {
				case "型":
					if len(f) < 3 {
						fail("%s 項目が必要です", loc)
					}
					fs := fields(strings.TrimSpace(strings.TrimPrefix(text, name)), loc)
					s.checkFields(fs, loc)
					s.records[name] = fs
				case "列挙":
					if len(f) < 3 {
						fail("%s 列挙には二つ以上の値が必要です", loc)
					}
					values := map[string]bool{}
					for _, v := range f[1:] {
						if !ident(v) || values[v] {
							fail("%s 列挙値が重複または不正です", loc)
						}
						values[v] = true
					}
					s.enums[name] = values
				default:
					if len(f) != 1 {
						fail("%s 型名を一つ指定してください", loc)
					}
					s.aliases[name] = tag
				}
			case "性質", "関数", "概念":
				short := text
				var params []Field
				if tag != "概念" {
					m := signature.FindStringSubmatch(text)
					if m == nil {
						fail("%s 宣言を確認してください", loc)
					}
					short = m[1]
					params = fields(m[2], loc)
					s.checkFields(params, loc)
				}
				if !ident(short) {
					fail("%s 宣言を確認してください", loc)
				}
				name := module + "." + short
				if s.defs[name] != nil {
					fail("%s %s は定義済みです", loc, name)
				}
				d = &definition{name: name, params: params}
				if tag == "関数" {
					d.result = "infer"
				} else if tag == "概念" {
					d.conceptSource = id
				}
				s.defs[name] = d
				order = append(order, d)
				count++
			case "属性":
				if d == nil || d.conceptSource == "" || len(d.body) != 0 {
					fail("%s 属性は概念の制約・適用より前に書いてください", loc)
				}
				fs := fields(text, loc)
				s.checkFields(fs, loc)
				if len(fs) != 1 || fs[0].Name == "operation" {
					fail("%s 属性は1行に1つ指定してください。operation は予約語です", loc)
				}
				for _, f := range d.params {
					if f.Name == fs[0].Name {
						fail("%s 属性が重複しています %s", loc, f.Name)
					}
				}
				d.params = append(d.params, fs[0])
			case "前提", "保証", "適用", "返す", "制約":
				if d == nil || (d.result != "") != (tag == "返す") {
					fail("%s %s をここには書けません", loc, tag)
				}
				if d.conceptSource != "" {
					if len(d.params) == 0 || (tag != "制約" && tag != "適用") {
						fail("%s 概念には属性の後に制約または適用を書いてください", loc)
					}
				} else if tag == "制約" {
					fail("%s 制約は概念に書いてください", loc)
				}
				// A constraint is always an obligation, never an assumption.
				if tag == "制約" {
					tag = "保証"
				}
				d.body = append(d.body, clause{tag, text, loc})
			default:
				fail("%s 未知の宣言 %s", loc, tag)
			}
		}
		if count == 0 {
			fail("%s 概念、性質または関数が必要です", id)
		}
		delete(visiting, id)
		done[id] = true
	}
	for _, p := range paths {
		load("", p)
	}
	lib = Library{}
	for _, d := range order {
		c := compiler{schema: s, stack: map[string]bool{}}
		args := make([]*node, len(d.params))
		for i, p := range d.params {
			args[i] = &node{op: "var", name: p.Name, typ: p.Type}
		}
		contract := &Contract{Name: d.name, ConceptSource: d.conceptSource, Params: d.params, schema: s}
		if d.result == "" {
			c.expand(d, args, contract)
		} else {
			c.expand(d, args, nil)
		}
		if d.result == "" {
			lib[d.name] = contract
		}
	}
	return lib, nil
}

func inner(t string) (string, string) {
	k, v, ok := strings.Cut(t, "[")
	if ok && strings.HasSuffix(v, "]") {
		return k, strings.TrimSuffix(v, "]")
	}
	return "", ""
}
func (s *Schema) valid(t string) bool {
	for i := 0; i < 16; i++ {
		switch t {
		case "整数", "文字列", "真偽値":
			return true
		}
		if s.records[t] != nil || s.enums[t] != nil || s.aliases[t] != "" {
			return true
		}
		k, v := inner(t)
		if k != "集合" && k != "列" && k != "写像" {
			return false
		}
		t = v
	}
	return false
}
func (s *Schema) checkFields(fs []Field, loc string) {
	for _, f := range fs {
		if !s.valid(f.Type) {
			fail("%s 未定義の型 %s", loc, f.Type)
		}
	}
}

type node struct {
	op, name, typ string
	args          []*node
	value         any
}
type compiler struct {
	schema      *Schema
	stack       map[string]bool
	loc, module string
	cost        int
}

func (c *compiler) expand(d *definition, args []*node, out *Contract) *node {
	if len(args) != len(d.params) {
		fail("%s %s の引数は %d 個です", c.loc, d.name, len(d.params))
	}
	if c.stack[d.name] || len(c.stack) > 64 {
		fail("%s 再帰または展開の深さを確認してください %s", c.loc, d.name)
	}
	if len(d.body) == 0 || d.result != "" && len(d.body) != 1 {
		fail("%s 本体を確認してください", d.name)
	}
	if (d.result == "") != (out != nil) {
		fail("%s 性質と関数を区別してください %s", c.loc, d.name)
	}
	env := map[string]*node{}
	for i, p := range d.params {
		if args[i].typ != p.Type {
			fail("%s %s.%s は %s が必要です（実際は %s）", c.loc, d.name, p.Name, p.Type, args[i].typ)
		}
		env[p.Name] = args[i]
	}
	old, mod := c.loc, c.module
	c.module, _, _ = strings.Cut(d.name, ".")
	c.stack[d.name] = true
	var result *node
	hasGuarantee := false
	for _, line := range d.body {
		c.loc = line.location
		expr, err := parser.ParseExpr(expandImplications(line.text, c.loc))
		if err != nil {
			fail("%s 式を確認してください %v", c.loc, err)
		}
		if line.tag == "適用" {
			call, ok := expr.(*ast.CallExpr)
			if !ok {
				fail("%s 性質を呼び出してください", c.loc)
			}
			c.call(call, env, out)
			hasGuarantee = true
			continue
		}
		result = c.expr(expr, env)
		if line.tag == "返す" {
			break
		}
		if result.typ != "真偽値" {
			fail("%s 条件は真偽値です", c.loc)
		}
		if line.tag == "保証" {
			hasGuarantee = true
		}
		out.Rules = append(out.Rules, Rule{line.tag, c.loc, line.text, result})
	}
	if out != nil && !hasGuarantee {
		fail("%s 保証がありません", d.name)
	}
	delete(c.stack, d.name)
	c.loc, c.module = old, mod
	return result
}
