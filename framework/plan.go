// Package framework binds applications to named contracts. All model and
// execution checks consume the very same type-checked definitions.
package framework

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/s4na/japanese2lean/internal/strictjson"
	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

// Comparisons follow input order. Wildcard adjacent bindings span operations.
const (
	ScopeCompare  = "compare"  // first and current
	ScopeAdjacent = "adjacent" // previous and current
)

type Binding struct {
	Scope         string            `json:"scope,omitempty"`
	GroupBy       []string          `json:"groupBy,omitempty"`
	OptionalGroup bool              `json:"optionalGroup,omitempty"`
	IncludeFirst  bool              `json:"includeFirst,omitempty"`
	Operation     string            `json:"operation"`
	Property      string            `json:"property"`
	Args          map[string]string `json:"args"`
	contract      *kernel.Contract
}
type Plan struct {
	Imports    []string  `json:"imports"`
	Model      string    `json:"model,omitempty"`
	Sources    []string  `json:"sources,omitempty"`
	Operations []string  `json:"operations,omitempty"`
	Checks     []Binding `json:"checks"`
	dir        string
}

func validName(name string) bool {
	return name != "" && name == strings.TrimSpace(name)
}

func validOperation(name string) bool { return validName(name) && name != "*" }

func (p *Plan) file(name string) string {
	if filepath.IsAbs(name) {
		return name
	}
	return filepath.Join(p.dir, name)
}
func Load(file string) (*Plan, error) {
	data, err := os.ReadFile(file)
	if err != nil {
		return nil, err
	}
	return LoadData(data, filepath.Dir(file))
}

// LoadConcepts requires one or more observations for every concept declared
// in file. Imported definitions are available for composition only.
func LoadConcepts(file string) (*Plan, error) {
	id, err := filepath.Abs(file)
	if err != nil {
		return nil, err
	}
	lib, err := kernel.Load([]string{id}, libraries.Read)
	if err != nil {
		return nil, err
	}
	var names []string
	for name, c := range lib {
		if c.ConceptSource == id {
			names = append(names, name)
		}
	}
	if len(names) == 0 {
		return nil, fmt.Errorf("%s に概念がありません", file)
	}
	slices.Sort(names)
	p := &Plan{Imports: []string{id}}
	for _, name := range names {
		_, op, _ := strings.Cut(name, ".")
		args := map[string]string{}
		for _, f := range lib[name].Params {
			args[f.Name] = f.Name
		}
		p.Checks = append(p.Checks, Binding{Operation: op, Property: name, Args: args})
	}
	if err := p.bind(lib); err != nil {
		return nil, err
	}
	return p, nil
}

// LoadData loads a plan from memory. Relative imports and the model path are
// resolved from dir, just as if the plan file had been read from that directory.
func LoadData(data []byte, dir string) (*Plan, error) {
	p := &Plan{dir: dir}
	if err := strictjson.Decode(data, p); err != nil {
		return nil, err
	}
	if p.Model != "" && !validName(p.Model) {
		return nil, fmt.Errorf("model のパスを確認してください")
	}
	for _, group := range [][]string{p.Imports, p.Sources} {
		for _, name := range group {
			if !validName(name) {
				return nil, fmt.Errorf("imports と sources のパスを確認してください")
			}
		}
	}
	for _, name := range p.Operations {
		if !validOperation(name) {
			return nil, fmt.Errorf("operations の操作名を確認してください")
		}
	}
	lib, err := kernel.Load(p.Imports, func(from, path string) (string, string, error) {
		if from == "" {
			if !filepath.IsAbs(path) && !strings.HasPrefix(path, "std:") {
				path = filepath.Join(dir, path)
			}
		}
		return libraries.Read(from, path)
	})
	if err != nil {
		return nil, err
	}
	if err := p.bind(lib); err != nil {
		return nil, err
	}
	return p, nil
}

func validPath(path string) bool {
	if strings.HasPrefix(path, "=") {
		return false
	}
	for _, part := range strings.Split(path, ".") {
		if !validName(part) {
			return false
		}
	}
	return true
}

func (b Binding) validateScope(model bool) error {
	if b.OptionalGroup && (len(b.GroupBy) != 1 || strings.Contains(b.GroupBy[0], ".")) {
		return fmt.Errorf("optionalGroup を使う場合は groupBy に最上位の項目を一つ指定してください")
	}
	if b.Scope == "" {
		if b.GroupBy != nil || b.IncludeFirst {
			return fmt.Errorf("groupBy と includeFirst は比較のときだけ指定できます")
		}
		return nil
	}
	if model || (b.Scope != ScopeCompare && b.Scope != ScopeAdjacent) {
		return fmt.Errorf("scope は実行記録の比較に使います。compare か adjacent を指定してください")
	}
	if b.IncludeFirst && b.Scope != ScopeCompare {
		return fmt.Errorf("includeFirst は compare で使ってください")
	}
	if b.GroupBy != nil && len(b.GroupBy) == 0 {
		return fmt.Errorf("groupBy には項目名が必要です")
	}
	seen := map[string]bool{}
	for _, path := range b.GroupBy {
		if !validPath(path) || seen[path] {
			return fmt.Errorf("groupBy の項目名と重複を確認してください")
		}
		seen[path] = true
	}
	return nil
}

func (b Binding) baselineName() string {
	if b.Scope == ScopeAdjacent {
		return "previous"
	}
	return "first"
}

func (p *Plan) bind(lib kernel.Library) error {
	if len(p.Checks) == 0 {
		return fmt.Errorf("checks は1件以上必要です")
	}
	if p.Model != "" && (len(p.Sources) > 0 || len(p.Operations) > 0) {
		return fmt.Errorf("モデルと実装は別の計画で指定してください")
	}
	for i := range p.Checks {
		b := &p.Checks[i]
		b.contract = lib[b.Property]
		if b.contract == nil || !validName(b.Operation) {
			return fmt.Errorf("checks[%d] 操作名か性質を確認してください %s", i, b.Property)
		}
		if len(b.Args) != len(b.contract.Params) {
			return fmt.Errorf("%s 引数の数が違います", b.Property)
		}
		if err := b.validateScope(p.Model != ""); err != nil {
			return fmt.Errorf("checks[%d] %w", i, err)
		}
		base := b.baselineName()
		baseline, current := false, false
		dynamic := false
		for _, f := range b.contract.Params {
			path := b.Args[f.Name]
			if literal, ok := strings.CutPrefix(path, "="); ok {
				var value any
				if p.Model != "" || strictjson.Decode([]byte(literal), &value) != nil || value == nil {
					return fmt.Errorf("%s 引数 %s の定数が不正です", b.Property, f.Name)
				}
				continue
			}
			dynamic = true
			if b.Scope != "" {
				switch {
				case strings.HasPrefix(path, base+"."):
					baseline = true
				case strings.HasPrefix(path, "current."):
					current = true
				default:
					return fmt.Errorf("%s 引数 %s には %s. か current. が必要です", b.Property, f.Name, base)
				}
			}
			if !validPath(path) {
				return fmt.Errorf("%s 引数 %s の項目名を確認してください", b.Property, f.Name)
			}
		}
		if b.Scope != "" && (!baseline || !current) {
			return fmt.Errorf("%s には %s と current の両方が必要です", b.Property, base)
		}
		if !dynamic {
			return fmt.Errorf("%s に観測する項目が必要です", b.Property)
		}
	}
	return nil
}

// Expand inserts all assumptions as extra claims. In particular a caller
// cannot make a failing proof succeed by narrowing the model's inputs.
func (p *Plan) Expand() (string, error) {
	if p.Model == "" {
		return "", fmt.Errorf("model を指定してください")
	}
	data, err := os.ReadFile(p.file(p.Model))
	if err != nil {
		return "", err
	}
	src := strings.ReplaceAll(string(data), "\r\n", "\n")
	lines := strings.Split(src, "\n")
	locations := map[string]int{}
	kind := map[string]string{}
	machine := false
	current := ""
	for i, line := range lines {
		l := strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(l, "システム「"):
			machine = true
		case strings.HasPrefix(l, "仕様「"):
			locations["保証"] = len(lines)
			kind["保証"] = "    "
		case strings.HasPrefix(l, "操作「") || strings.HasPrefix(l, "トランザクション「"):
			if !machine {
				return "", fmt.Errorf("不正な操作です")
			}
			if current == "" {
				locations["不変"] = i
				kind["不変"] = "  不変 "
			}
			_, name, _ := strings.Cut(l, "「")
			current = strings.TrimSuffix(name, "」")
			if current == "不変" || current == "保証" || strings.HasSuffix(current, "（取消）") {
				return "", fmt.Errorf("操作名が予約語です %s", current)
			}
			kind[current] = "    確定後 "
			if strings.HasPrefix(l, "トランザクション") {
				kind[current+"（取消）"] = "    ロールバック後 "
			}
		}
		if current != "" && l != "" && !strings.HasPrefix(l, "#") {
			locations[current] = i + 1
			if _, ok := kind[current+"（取消）"]; ok {
				locations[current+"（取消）"] = i + 1
			}
		}
	}
	insert := map[int][]string{}
	seen := map[int]map[string]bool{}
	for _, b := range p.Checks {
		index, ok := locations[b.Operation]
		if !ok {
			return "", fmt.Errorf("モデルに対象がありません %s", b.Operation)
		}
		assertions, err := b.contract.Assertions(b.Args)
		if err != nil {
			return "", fmt.Errorf("%s %w", b.Property, err)
		}
		for _, v := range assertions {
			if seen[index] == nil {
				seen[index] = map[string]bool{}
			}
			line := kind[b.Operation] + v
			if !seen[index][line] {
				insert[index] = append(insert[index], line)
				seen[index][line] = true
			}
		}
	}
	var out []string
	for i, l := range lines {
		out = append(out, insert[i]...)
		out = append(out, l)
	}
	out = append(out, insert[len(lines)]...)
	return strings.TrimRight(strings.Join(out, "\n"), "\n") + "\n", nil
}
