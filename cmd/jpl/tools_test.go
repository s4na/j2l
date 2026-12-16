package main

import (
	"strings"
	"testing"
)

func TestFormat(t *testing.T) {
	src := "仕様「注文  A」\r\n入力\r\n# 注記  1\r\nx　は\t整数（単位  A）\r\n保証\nx   =    x"
	want := "仕様「注文  A」\n\n  入力\n    # 注記  1\n    x は 整数（単位  A）\n\n  保証\n    x = x\n"
	if got := format(src); got != want || format(got) != got {
		t.Fatalf("format = %q", got)
	}
}

func TestLint(t *testing.T) {
	src := "仕様「例」\n入力\nx は 整数\n前提\nx は 0以上\n操作\n# 空欄\n保証\nx は 0以上\nx  は 0以上"
	issues := lint(src)
	if len(issues) != 2 || !strings.HasPrefix(issues[0], "6:") || !strings.HasPrefix(issues[1], "10:") {
		t.Fatalf("%v", issues)
	}
}
