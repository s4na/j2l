package kernel

import (
	"math/big"
	"regexp"
	"strings"
)

// Lower the linear integer fragment to JPL. The existing parser, dimensional
// checks, Lean proofs and Quint export then all operate on the same source.
var fieldName = regexp.MustCompile(`^(変更前\.)?[\p{L}_][\p{L}\p{N}_]*$`)

type lower struct {
	names map[string]string
	fuel  int
}

func (l *lower) tick() {
	l.fuel--
	if l.fuel < 0 {
		fail("モデルへの展開が大きすぎます")
	}
}
func (l *lower) sum(n *node, negative bool, terms *[]string) {
	l.tick()
	switch n.op {
	case "+", "-":
		l.sum(n.args[0], negative, terms)
		l.sum(n.args[1], negative != (n.op == "-"), terms)
	case "neg":
		l.sum(n.args[0], !negative, terms)
	case "var", "literal":
		val := l.names[n.name]
		if n.op == "literal" {
			val = n.value.(*big.Int).String()
		}
		if negative {
			*terms = append(*terms, "-", val)
		} else {
			*terms = append(*terms, "+", val)
		}
	default:
		fail("この数式は実行時の照合専用です %s", n.op)
	}
}
func (l *lower) linear(n *node) string {
	terms := []string{"0"}
	l.sum(n, false, &terms)
	if terms[1] == "+" {
		terms = terms[2:]
	}
	return strings.Join(terms, " ")
}

// Convert Boolean combinations to a conjunction of disjunctions, since JPL
// uses one assertion per line and gives AND higher precedence than OR.
func (l *lower) clauses(n *node, neg bool) []string {
	l.tick()
	switch n.op {
	case "!":
		return l.clauses(n.args[0], !neg)
	case "var":
		op := " = 1"
		if neg {
			op = " = 0"
		}
		return []string{l.names[n.name] + op}
	case "literal":
		if n.value.(bool) != neg {
			return []string{"0 = 0"}
		}
		return []string{"0 = 1"}
	case "&&", "||", "ならば":
		a := l.clauses(n.args[0], neg != (n.op == "ならば"))
		b := l.clauses(n.args[1], neg)
		if (n.op == "&&") != neg {
			return append(a, b...)
		}
		var out []string
		for _, x := range a {
			for _, y := range b {
				l.tick()
				if len(x)+len(y) > 8192 || len(out) >= 128 {
					fail("論理式の展開が大きすぎます")
				}
				out = append(out, x+" または "+y)
			}
		}
		return out
	case "==", "!=", "<=", ">=", "<", ">":
		if n.args[0].typ == "真偽値" {
			a, b := n.args[0], n.args[1]
			both := operation("&&", "真偽値", operation("ならば", "真偽値", a, b), operation("ならば", "真偽値", b, a))
			return l.clauses(both, neg != (n.op == "!="))
		}
		if n.args[0].typ != "整数" {
			fail("この型の比較は実行時の照合専用です %s", n.args[0].typ)
		}
		op := n.op
		if neg {
			op = map[string]string{"==": "!=", "!=": "==", "<=": ">", ">=": "<", "<": ">=", ">": "<="}[op]
		}
		suffix := map[string]string{"==": "と等しい", "!=": "と異なる", "<=": "以下", ">=": "以上", "<": "未満", ">": "より大きい"}[op]
		return []string{l.linear(n.args[0]) + " は " + l.linear(n.args[1]) + " " + suffix}
	}
	fail("この式は実行時の照合専用です %s", n.op)
	return nil
}

// Assertions deliberately turns preconditions into goals, never axioms.
func (c *Contract) Assertions(names map[string]string) (lines []string, err error) {
	defer catch(&err)
	l := lower{names, 4096}
	for _, p := range c.Params {
		if !fieldName.MatchString(names[p.Name]) {
			fail("%s の対応先はモデルの項目名で指定してください", p.Name)
		}
		switch p.Type {
		case "整数":
		case "真偽値":
			x := names[p.Name]
			lines = append(lines, x+" = 0 または "+x+" = 1")
		default:
			fail("型 %s は実行時の照合専用です", p.Type)
		}
	}
	for _, r := range c.Rules {
		lines = append(lines, l.clauses(r.expr, false)...)
	}
	return lines, nil
}
