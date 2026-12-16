// Package framework binds applications to named contracts. All model and
// execution checks consume the very same type-checked definitions.
package framework

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

type Binding struct {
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

func decode(data []byte, out any) error {
	d := json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	d.UseNumber()
	if err := d.Decode(out); err != nil {
		return err
	}
	if d.Decode(new(any)) != io.EOF {
		return fmt.Errorf("JSON の末尾に余分なデータがあります")
	}
	return nil
}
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
	p := &Plan{dir: filepath.Dir(file)}
	if err = decode(data, p); err != nil {
		return nil, err
	}
	lib, err := kernel.Load(p.Imports, func(from, path string) (string, string, error) {
		if from == "" {
			from = file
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
		if b.contract == nil || strings.TrimSpace(b.Operation) == "" {
			return fmt.Errorf("checks[%d] 操作名か性質を確認してください %s", i, b.Property)
		}
		if len(b.Args) != len(b.contract.Params) {
			return fmt.Errorf("%s 引数の数が違います", b.Property)
		}
		dynamic := false
		for _, f := range b.contract.Params {
			path := b.Args[f.Name]
			if !strings.HasPrefix(path, "=") {
				dynamic = true
			}
			if path == "" {
				return fmt.Errorf("%s 引数 %s が必要です", b.Property, f.Name)
			}
			if p.Model == "" && strings.HasPrefix(path, "=") {
				var value any
				if decode([]byte(path[1:]), &value) != nil || value == nil {
					return fmt.Errorf("%s 定数が不正です", b.Property)
				}
			}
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
