package kernel_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/kernel"
)

func TestImplication(t *testing.T) {
	const prefix = "ライブラリ 判定\n性質 条件(A 真偽値, B 真偽値, C 真偽値)\n  保証 "
	load := func(expr string) (*kernel.Contract, error) {
		lib, err := kernel.Load([]string{"test"}, func(_, path string) (string, string, error) {
			return path, prefix + expr, nil
		})
		return lib["判定.条件"], err
	}
	names := map[string]string{"A": "A", "B": "B", "C": "C"}
	for _, tc := range []struct {
		expr, legacy string
		want         func(a, b, c bool) bool
	}{
		{"Aならば、B", "ならば(A, B)", func(a, b, c bool) bool { return !a || b }},
		{"Aならば、B // Cならば、A", "ならば(A, B)", func(a, b, c bool) bool { return !a || b }},
		{"A || B ならば、 B && C", "ならば(A || B, B && C)", func(a, b, c bool) bool { return !(a || b) || b && c }},
		{"Aならば、(Bならば、C)", "ならば(A, ならば(B, C))", func(a, b, c bool) bool { return !a || !b || c }},
		{"(Aならば、B)ならば、C", "ならば(ならば(A, B), C)", func(a, b, c bool) bool { return a && !b || c }},
		{"(Aならば、B) && (Bならば、C)", "ならば(A, B) && ならば(B, C)", func(a, b, c bool) bool { return (!a || b) && (!b || c) }},
	} {
		t.Run(tc.expr, func(t *testing.T) {
			var previous []string
			for _, expr := range []string{tc.legacy, tc.expr} {
				rule, err := load(expr)
				if err != nil {
					t.Fatal(err)
				}
				lines, err := rule.Assertions(names)
				if err != nil || (previous != nil && !slices.Equal(previous, lines)) {
					t.Fatalf("model: %v, %v vs %v", err, previous, lines)
				}
				previous = lines
				for i := range 8 {
					a, b, c := i&1 != 0, i&2 != 0, i&4 != 0
					row := map[string]any{"A": a, "B": b, "C": c}
					issues, err := rule.Check(row)
					if err != nil || (len(issues) == 0) != tc.want(a, b, c) {
						t.Fatalf("%s %v: %v %v", expr, row, issues, err)
					}
					if len(issues) > 0 && issues[0].Expression != expr {
						t.Fatalf("lost source expression: %+v", issues)
					}
				}
			}
		})
	}
	for _, expr := range []string{"ならば、B", "Aならば、", "Aならば、Bならば、C", "Aならば、1", "0ならば、B", "Aならば、B)"} {
		if _, err := load(expr); err == nil || !strings.Contains(err.Error(), "test:3") {
			t.Fatalf("%s: expected an error at the source line, got %v", expr, err)
		}
	}
}

func TestImplicationDoesNotCallUserFunction(t *testing.T) {
	const header = "ライブラリ 例\n関数 ならば(x 整数, y 整数)\n  返す x == y\n性質 検査(A 整数, B 整数)\n  保証 "
	for _, expr := range []string{"ならば(A, B)", "Aならば、B"} {
		_, err := kernel.Load([]string{"test"}, func(_, path string) (string, string, error) {
			return path, header + expr, nil
		})
		if (err == nil) != (expr == "ならば(A, B)") {
			t.Fatalf("%s: %v", expr, err)
		}
	}
}

func TestImplicationInArguments(t *testing.T) {
	const src = `ライブラリ 判定
関数 一致(x 真偽値, y 真偽値)
  返す x == y
性質 条件(本文 文字列, 一覧 列[整数])
  保証 一致(trueならば、本文 == "aならば、b", falseならば、false)
  保証 すべて(一覧, 数, 数 > 0ならば、数 <= 3)`
	lib, err := kernel.Load([]string{"test"}, func(_, path string) (string, string, error) {
		return path, src, nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		text          string
		n, violations int
	}{{"aならば、b", 3, 0}, {"other", 3, 1}, {"aならば、b", 4, 1}, {"other", 4, 2}} {
		findings, err := lib["判定.条件"].Check(map[string]any{"本文": tc.text, "一覧": []any{0, tc.n}})
		if err != nil || len(findings) != tc.violations {
			t.Fatal(tc, findings, err)
		}
	}
}
