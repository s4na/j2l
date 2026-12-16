// Package framework binds applications to named contracts. All model and
// execution checks consume the very same type-checked definitions.
package framework

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/s4na/japanese2lean/internal/strictjson"
	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

// ScopeCompare compares each later observation with the first one for the
// same operation, even when records for different operations are interleaved.
const ScopeCompare = "compare"

type Binding struct {
	Scope     string            `json:"scope,omitempty"`
	Operation string            `json:"operation"`
	Property  string            `json:"property"`
	Args      map[string]string `json:"args"`
	contract  *kernel.Contract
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
		if b.Scope != "" && (b.Scope != ScopeCompare || p.Model != "") {
			return fmt.Errorf("checks[%d] 実行記録の比較にだけ scope に compare を指定できます", i)
		}
		first, current := false, false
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
			if b.Scope == ScopeCompare {
				switch {
				case strings.HasPrefix(path, "first."):
					first = true
				case strings.HasPrefix(path, "current."):
					current = true
				default:
					return fmt.Errorf("%s 引数 %s には first. か current. が必要です", b.Property, f.Name)
				}
			}
			for _, part := range strings.Split(path, ".") {
				if !validName(part) {
					return fmt.Errorf("%s 引数 %s の項目名を確認してください", b.Property, f.Name)
				}
			}
		}
		if b.Scope == ScopeCompare && (!first || !current) {
			return fmt.Errorf("%s には first と current の両方が必要です", b.Property)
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
