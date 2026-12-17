package main

import (
	"fmt"
	"strings"
)

func heading(line, section string) bool {
	switch line {
	case "事実":
		return section == ""
	case "規則":
		return section == "事実"
	case "入力", "前提", "操作", "保証":
		return true
	}
	return false
}

func trim(line string) string {
	return strings.Trim(line, " \t\r\v\f　")
}

// Keep the same separators as the Lean parser. Other Unicode spaces can be part of a name.
func compact(line string) string {
	return strings.Join(strings.FieldsFunc(line, func(c rune) bool { return c == ' ' || c == '\t' || c == '　' }), " ")
}

func lint(src string) []string {
	var issues []string
	section := ""
	start, count := 0, 0
	seen := map[string]int{}
	finish := func() {
		if section != "" && count == 0 {
			issues = append(issues, fmt.Sprintf("%d: 「%s」に項目がありません", start, section))
		}
	}
	for i, raw := range strings.Split(src, "\n") {
		line := trim(raw)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if heading(line, section) {
			finish()
			section, start, count = line, i+1, 0
			clear(seen)
			continue
		}
		count++
		if section != "前提" && section != "保証" && section != "事実" && section != "規則" {
			continue
		}
		key := compact(line)
		if n, ok := seen[key]; ok {
			issues = append(issues, fmt.Sprintf("%d: 「%s」が%d行目と重複しています", i+1, section, n))
		} else {
			seen[key] = i + 1
		}
	}
	finish()
	return issues
}
