package main

import (
	"os/exec"
	"slices"
	"testing"
)

func TestCoverageCounts(t *testing.T) {
	roles := coverageLines("仕様「例」\n 操作\n 残り = 1\n 保証\n 残り = 1\n# コメント")
	p := coveragePlan{Items: []coverageItem{
		{ID: "a", Requirement: "A", Operation: "f", Status: "COVERED", ModelLine: 3, GuaranteeLine: 5},
		{ID: "b", Requirement: "B", Operation: "f", Status: "UNGUARDED", ModelLine: 3},
		{ID: "c", Requirement: "C", Status: "UNKNOWN", Reason: "調査中"},
		{ID: "d", Requirement: "D", Status: "OUT_OF_SCOPE", Reason: "別の処理"},
		{ID: "e", Requirement: "E", Status: "MISSING"},
	}}
	r, err := summarizeCoverage(p, []string{"f", "g"}, roles)
	if err != nil || r.Total != 4 || *r.ModelPercent != 50 || *r.GuaranteePercent != 25 || !slices.Equal(r.Unmapped, []string{"g"}) {
		t.Fatal(r, err)
	}
	for _, bad := range []coverageItem{
		{ID: "b", Requirement: "F", Status: "MISSING"},
		{ID: "a", Requirement: "A", Operation: "f", Status: "COVERED", ModelLine: 3, GuaranteeLine: 6},
		{ID: "a", Requirement: "A", Operation: "f", Status: "COVERED", ModelLine: 5, GuaranteeLine: 3},
		{ID: "a", Requirement: "A", Operation: "x", Status: "UNGUARDED", ModelLine: 3},
		{ID: "a", Requirement: "A", Status: "OUT_OF_SCOPE"},
		{ID: "a", Requirement: "A", Status: "MISSING", ModelLine: 3},
	} {
		p.Items[0] = bad
		if _, err := summarizeCoverage(p, []string{"f"}, roles); err == nil {
			t.Fatal(bad)
		}
	}
	p.Items = p.Items[3:4]
	if r, err := summarizeCoverage(p, nil, roles); err != nil || r.ModelPercent != nil || r.GuaranteePercent != nil {
		t.Fatal(r, err)
	}
}

func TestCoverageExample(t *testing.T) {
	if _, err := exec.LookPath("ruby"); err != nil {
		t.Skip("Ruby unavailable")
	}
	r, err := readCoverage("../..", "../../examples/coverage.json")
	if err != nil || r.Total != 2 || r.Guaranteed != 1 || !slices.Equal(r.Unmapped, []string{"demo-rails-app/app/models/order.rb#Order.cancel"}) {
		t.Fatal(r, err)
	}
}

func TestCoverageSystem(t *testing.T) {
	roles := coverageLines("システム「例」\n 初期 合計 = 0\n 不変 合計 は 0以上\n 操作「購入」\n 更新 合計 = 1\n 確定後 合計 = 1")
	if roles[3] != "guarantee" || roles[4] != "model" || roles[5] != "model" || roles[6] != "guarantee" {
		t.Fatal(roles)
	}
}

func TestCoverageSectionAndWhitespace(t *testing.T) {
	roles := coverageLines("仕様「例」\n入力\n更新 は 整数\n操作\n結果 = 更新\n保証\n更新 = 結果")
	if roles[3] != "" || roles[5] != "model" || roles[7] != "guarantee" {
		t.Fatal(roles)
	}
	roles = coverageLines("システム「例」\n更新　残数 = 0\n確定後\t残数 = 0")
	if roles[2] != "model" || roles[3] != "guarantee" {
		t.Fatal(roles)
	}
}
