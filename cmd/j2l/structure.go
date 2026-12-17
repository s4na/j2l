package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/s4na/j2l/adapters/inventory"
	"github.com/s4na/j2l/internal/strictjson"
)

type structurePlan struct {
	Sources     []string        `json:"sources"`
	Model       string          `json:"model"`
	ModelSHA256 string          `json:"modelSHA256,omitempty"`
	Links       []structureLink `json:"links"`
}

type structureLink struct {
	ID           string `json:"id"`
	MethodSHA256 string `json:"methodSHA256"`
	ModelLine    int    `json:"modelLine"`
}

type structureSite struct {
	inventory.Site
	ID        string `json:"id,omitempty"`
	Status    string `json:"status"`
	ModelLine int    `json:"modelLine,omitempty"`
}

type structureCount struct {
	Total   int      `json:"total"`
	Covered int      `json:"covered"`
	Percent *float64 `json:"percent"`
}

var structureKinds = []string{"method", "branch", "assignment", "call"}

type structureReport struct {
	ModelSHA256 string                    `json:"modelSHA256"`
	Counts      map[string]structureCount `json:"counts"`
	Sites       []structureSite           `json:"sites"`
	Stale       []structureLink           `json:"stale"`
	Unknown     int                       `json:"unknown"`
}

func digest(data []byte) string { return fmt.Sprintf("%x", sha256.Sum256(data)) }

func validDigest(s string) bool {
	if len(s) != 64 || strings.ToLower(s) != s {
		return false
	}
	_, err := hex.DecodeString(s)
	return err == nil
}

func readStructure(path string) (structureReport, error) {
	var p structurePlan
	var empty structureReport
	raw, err := os.ReadFile(path)
	if err != nil {
		return empty, err
	}
	if err = strictjson.Decode(raw, &p); err != nil {
		return empty, err
	}
	if len(p.Sources) == 0 || strings.TrimSpace(p.Model) == "" {
		return empty, fmt.Errorf("sources と model が必要です")
	}
	for _, source := range p.Sources {
		if strings.TrimSpace(source) == "" {
			return empty, fmt.Errorf("sources に空のパスがあります")
		}
	}
	dir := filepath.Dir(path)
	model := p.Model
	if !filepath.IsAbs(model) {
		model = filepath.Join(dir, model)
	}
	data, err := os.ReadFile(model)
	if err != nil {
		return empty, err
	}
	if !utf8.Valid(data) || len(strings.TrimSpace(string(data))) == 0 {
		return empty, fmt.Errorf("モデルは空でない UTF-8 で指定してください")
	}
	sites, err := inventory.RubyStructure(dir, p.Sources)
	if err != nil {
		return empty, err
	}
	return compareStructure(p, sites, data)
}

func compareStructure(p structurePlan, sites []inventory.Site, model []byte) (structureReport, error) {
	r := structureReport{ModelSHA256: digest(model), Counts: map[string]structureCount{}, Sites: []structureSite{}, Stale: []structureLink{}}
	for _, kind := range structureKinds {
		r.Counts[kind] = structureCount{}
	}
	if (len(p.Links) > 0 || p.ModelSHA256 != "") && !validDigest(p.ModelSHA256) {
		return r, fmt.Errorf("対応付けには modelSHA256 が必要です")
	}
	roles := coverageLines(string(model))
	links := map[string]structureLink{}
	for _, link := range p.Links {
		if !validDigest(link.ID) || !validDigest(link.MethodSHA256) || link.ModelLine < 1 {
			return r, fmt.Errorf("id、methodSHA256、modelLine を確認してください")
		}
		if _, ok := links[link.ID]; ok {
			return r, fmt.Errorf("id が重複しています %s", link.ID)
		}
		if p.ModelSHA256 == r.ModelSHA256 && roles[link.ModelLine] != "model" {
			return r, fmt.Errorf("%d 行目はモデルの操作ではありません", link.ModelLine)
		}
		links[link.ID] = link
	}

	// Ripper visits sites in tree order, including multiple calls at one location.
	// A matching ordinal alone never transfers coverage across edits.
	ordinal := map[[4]string]int{}
	for _, s := range sites {
		entry := structureSite{Site: s, Status: "UNKNOWN"}
		if s.Kind == "unknown" {
			r.Unknown++
			r.Sites = append(r.Sites, entry)
			continue
		}
		key := [4]string{s.File, s.Method, s.Kind, s.Syntax}
		ordinal[key]++
		encoded, _ := json.Marshal(key)
		entry.ID = digest(fmt.Appendf(nil, "ruby-v1:%s:%d", encoded, ordinal[key]))
		count := r.Counts[s.Kind]
		count.Total++
		link, ok := links[entry.ID]
		switch {
		case !ok:
			entry.Status = "MISSING"
		case p.ModelSHA256 != r.ModelSHA256:
			entry.Status = "MODEL_CHANGED"
		case s.MethodSHA256 != link.MethodSHA256:
			entry.Status = "CHANGED"
		default:
			entry.Status = "COVERED"
			entry.ModelLine = link.ModelLine
			count.Covered++
		}
		delete(links, entry.ID)
		r.Counts[s.Kind] = count
		r.Sites = append(r.Sites, entry)
	}
	for _, link := range p.Links {
		if _, ok := links[link.ID]; ok {
			r.Stale = append(r.Stale, link)
		}
	}
	for kind, c := range r.Counts {
		if c.Total > 0 {
			v := 100 * float64(c.Covered) / float64(c.Total)
			c.Percent = &v
			r.Counts[kind] = c
		}
	}
	return r, nil
}

func (r structureReport) complete() bool {
	if len(r.Stale) > 0 || r.Unknown > 0 || r.Counts["method"].Total == 0 {
		return false
	}
	for _, c := range r.Counts {
		if c.Total != c.Covered {
			return false
		}
	}
	return true
}

func structureCLI(args []string) int {
	asJSON := len(args) == 2 && args[1] == "--json"
	if !asJSON && len(args) != 1 {
		return usage()
	}
	r, err := readStructure(args[0])
	if err != nil {
		return problem(err)
	}
	if asJSON {
		if err = json.NewEncoder(os.Stdout).Encode(r); err != nil {
			return problem(err)
		}
	} else {
		for _, kind := range structureKinds {
			c := r.Counts[kind]
			if c.Percent == nil {
				fmt.Println(kind, "対象なし")
				continue
			}
			fmt.Printf("%s %d/%d %.1f%%\n", kind, c.Covered, c.Total, *c.Percent)
		}
		for _, s := range r.Sites {
			if s.Status != "COVERED" {
				fmt.Printf("%s %s:%d:%d %s %s %s\n", s.Status, s.File, s.Line, s.Column, s.Method, s.Kind, s.Syntax)
			}
		}
		for _, link := range r.Stale {
			fmt.Println("STALE", link.ID)
		}
	}
	if !r.complete() {
		return 1
	}
	return 0
}
