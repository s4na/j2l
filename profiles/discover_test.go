package profiles

import (
	"slices"
	"strings"
	"testing"
)

func TestDiscover(t *testing.T) {
	candidates := Discover("雨が降る。\n注文をキャンセルできる。\n注文を取り消す。")
	var names []string
	for _, c := range candidates {
		if c.Line != 2 || !strings.Contains("注文をキャンセルできる。", c.Word) {
			t.Errorf("根拠が異なります %v", c)
		}
		names = append(names, c.Profile)
	}
	if !slices.Equal(names, []string{"std:checkout", "std:refund", "std:retry", "std:atomicity", "std:access"}) {
		t.Fatal(names)
	}
	if got := Discover("明日は晴れる。"); len(got) != 0 {
		t.Fatal(got)
	}
}

func TestEveryPlanIsDiscoverable(t *testing.T) {
	var words, names []string
	for _, topic := range topics {
		words = append(words, topic.words)
	}
	for _, c := range Discover(strings.Join(words, "\n")) {
		names = append(names, c.Profile)
	}
	slices.Sort(names)
	if !slices.Equal(names, Names()) {
		t.Fatalf("検査候補 %v、標準の検査計画 %v", names, Names())
	}
}
