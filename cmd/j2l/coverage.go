package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/s4na/j2l/adapters/inventory"
	"github.com/s4na/j2l/internal/strictjson"
)

type coveragePlan struct {
	Model   string         `json:"model"`
	Sources []string       `json:"sources"`
	Items   []coverageItem `json:"items"`
}

type coverageItem struct {
	ID            string `json:"id"`
	Requirement   string `json:"requirement"`
	Operation     string `json:"operation,omitempty"`
	ModelLine     int    `json:"modelLine,omitempty"`
	GuaranteeLine int    `json:"guaranteeLine,omitempty"`
	Status        string `json:"status"`
	Reason        string `json:"reason,omitempty"`
}

type coverageReport struct {
	Total            int            `json:"total"`
	Modeled          int            `json:"modeled"`
	Guaranteed       int            `json:"guaranteed"`
	ModelPercent     *float64       `json:"modelPercent"`
	GuaranteePercent *float64       `json:"guaranteePercent"`
	Counts           map[string]int `json:"counts"`
	Unmapped         []string       `json:"unmapped"`
	Items            []coverageItem `json:"items"`
}

// Classify line references only. A link is a reviewer's assertion, not a proof.
func coverageLines(data string) map[int]string {
	roles := map[int]string{}
	section := ""
	system := false
	normalize := strings.NewReplacer("　", " ", "\t", " ")
	for i, line := range strings.Split(data, "\n") {
		line = strings.TrimSpace(strings.SplitN(line, "#", 2)[0])
		if line == "" {
			continue
		}
		line = normalize.Replace(line)
		if strings.HasPrefix(line, "システム「") {
			system = true
			continue
		}
		if !system {
			switch line {
			case "入力", "前提", "保証", "操作":
				section = line
			default:
				switch section {
				case "操作":
					roles[i+1] = "model"
				case "保証":
					roles[i+1] = "guarantee"
				}
			}
			continue
		}
		switch {
		case strings.HasPrefix(line, "操作「"), strings.HasPrefix(line, "トランザクション「"):
			roles[i+1] = "model"
		case strings.HasPrefix(line, "更新 "), strings.HasPrefix(line, "初期 "):
			roles[i+1] = "model"
		case strings.HasPrefix(line, "不変 "), strings.HasPrefix(line, "確定後 "), strings.HasPrefix(line, "ロールバック後 "), strings.HasPrefix(line, "常にいずれ "):
			roles[i+1] = "guarantee"
		}
	}
	return roles
}

func summarizeCoverage(plan coveragePlan, names []string, roles map[int]string) (coverageReport, error) {
	r := coverageReport{Items: plan.Items, Counts: map[string]int{}, Unmapped: []string{}}
	if len(plan.Items) == 0 {
		return r, fmt.Errorf("items に要件を指定してください")
	}
	operations := map[string]bool{}
	for _, op := range names {
		operations[op] = false
	}
	ids := map[string]bool{}
	for _, item := range plan.Items {
		id := strings.TrimSpace(item.ID)
		if id == "" || ids[id] || strings.TrimSpace(item.Requirement) == "" {
			return r, fmt.Errorf("要件または一意の ID がありません %q", item.ID)
		}
		ids[id] = true
		if item.Operation != "" {
			if _, ok := operations[item.Operation]; !ok || strings.HasSuffix(item.Operation, "#?") {
				return r, fmt.Errorf("%s の操作が見つかりません %s", id, item.Operation)
			}
			operations[item.Operation] = true
		}
		modeled := item.Status == "COVERED" || item.Status == "UNGUARDED"
		guaranteed := item.Status == "COVERED"
		if modeled && item.Operation == "" {
			return r, fmt.Errorf("%s に実装の操作名が必要です", id)
		}
		switch item.Status {
		case "COVERED", "UNGUARDED", "MISSING":
		case "OUT_OF_SCOPE", "UNKNOWN":
			if strings.TrimSpace(item.Reason) == "" {
				return r, fmt.Errorf("%s に理由が必要です", id)
			}
		default:
			return r, fmt.Errorf("%s の判定が不明です", id)
		}
		if (item.ModelLine != 0) != modeled || (modeled && roles[item.ModelLine] != "model") ||
			(item.GuaranteeLine != 0) != guaranteed || (guaranteed && roles[item.GuaranteeLine] != "guarantee") {
			return r, fmt.Errorf("%s のモデル行または保証行と判定が一致しません", id)
		}
		r.Counts[item.Status]++
		if item.Status != "OUT_OF_SCOPE" {
			r.Total++
		}
		if modeled {
			r.Modeled++
		}
		if guaranteed {
			r.Guaranteed++
		}
	}
	for _, op := range names {
		if !operations[op] {
			r.Unmapped = append(r.Unmapped, op)
		}
	}
	if r.Total > 0 {
		m, g := 100*float64(r.Modeled)/float64(r.Total), 100*float64(r.Guaranteed)/float64(r.Total)
		r.ModelPercent, r.GuaranteePercent = &m, &g
	}
	return r, nil
}

func readCoverage(root, path string) (coverageReport, error) {
	var plan coveragePlan
	var empty coverageReport
	data, err := os.ReadFile(path)
	if err != nil {
		return empty, err
	}
	if err = strictjson.Decode(data, &plan); err != nil {
		return empty, err
	}
	dir := filepath.Dir(path)
	if plan.Model == "" || len(plan.Sources) == 0 {
		return empty, fmt.Errorf("model と sources が必要です")
	}
	for _, src := range plan.Sources {
		if strings.TrimSpace(src) == "" {
			return empty, fmt.Errorf("sources に空のパスがあります")
		}
	}
	model := plan.Model
	if !filepath.IsAbs(model) {
		model = filepath.Join(dir, model)
	}
	raw, err := os.ReadFile(model)
	if err != nil {
		return empty, err
	}
	if !utf8.Valid(raw) || len(strings.TrimSpace(string(raw))) == 0 {
		return empty, fmt.Errorf("モデルは空でない UTF-8 で指定してください")
	}
	names, err := inventory.Scan(dir, root, plan.Sources)
	if err != nil {
		return empty, err
	}
	return summarizeCoverage(plan, names, coverageLines(string(raw)))
}

func coverageCLI(core string, args []string) int {
	if len(args) > 0 && args[0] == "--ruby" {
		return structureCLI(args[1:])
	}
	asJSON := len(args) == 2 && args[1] == "--json"
	if !asJSON && len(args) != 1 {
		return usage()
	}
	r, err := readCoverage(filepath.Dir(filepath.Dir(core)), args[0])
	if err != nil {
		return problem(err)
	}
	if asJSON {
		if err = json.NewEncoder(os.Stdout).Encode(r); err != nil {
			return problem(err)
		}
	} else {
		for _, item := range r.Items {
			fmt.Printf("%s　%s　%s　%s\n", item.ID, item.Status, item.Requirement, item.Reason)
		}
		for _, op := range r.Unmapped {
			fmt.Println("未対応の操作　" + op)
		}
		if r.Total == 0 {
			fmt.Println("集計対象がないため算出できません")
		} else {
			fmt.Printf("モデル対応率 %.1f%%（%d/%d）　保証対応率 %.1f%%（%d/%d）\n", *r.ModelPercent, r.Modeled, r.Total, *r.GuaranteePercent, r.Guaranteed, r.Total)
		}
	}
	if r.Total == 0 || r.Guaranteed != r.Total || len(r.Unmapped) > 0 {
		return 1
	}
	return 0
}
