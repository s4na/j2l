// Package inventory lists declared operations. It never executes project code.
package inventory

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"go/ast"
	"go/parser"
	"go/printer"
	"go/token"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

//go:embed ruby.rb
var ruby string

//go:embed typescript.mjs
var typescript string

func symbols(file, root string) ([]string, error) {
	var cmd *exec.Cmd
	switch filepath.Ext(file) {
	case ".go":
		fs := token.NewFileSet()
		f, err := parser.ParseFile(fs, file, nil, 0)
		if err != nil {
			return nil, err
		}
		var out []string
		for _, decl := range f.Decls {
			fn, ok := decl.(*ast.FuncDecl)
			if !ok || fn.Body == nil {
				continue
			}
			name := fn.Name.Name
			if fn.Recv != nil {
				var b strings.Builder
				if err := printer.Fprint(&b, fs, fn.Recv.List[0].Type); err != nil {
					return nil, err
				}
				name = strings.TrimPrefix(b.String(), "*") + "." + name
			}
			out = append(out, name)
		}
		return out, nil
	case ".rb":
		cmd = exec.Command("ruby", "--disable-gems", "-e", ruby, "--", file)
	case ".ts", ".tsx", ".js", ".mjs", ".jsx":
		cmd = exec.Command("node", "--input-type=module", "-e", typescript, "--", "inventory", file)
		cmd.Dir = filepath.Join(root, "adapters", "inventory")
	default:
		return nil, fmt.Errorf("未対応のファイルです %s", file)
	}
	data, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("%s を解析できません。Ruby または adapters/typescript の依存を確認してください %w", file, err)
	}
	var out []string
	if err = json.Unmarshal(data, &out); err != nil {
		return nil, err
	}
	return out, nil
}

// Paths may name a single file or a directory. Keys use paths relative to the plan.
func Scan(dir, root string, paths []string) ([]string, error) {
	var out []string
	seen := map[string]bool{}
	for _, path := range paths {
		input, err := filepath.Abs(filepath.Join(dir, path))
		if err != nil {
			return nil, err
		}
		if filepath.IsAbs(path) {
			input = path
		}
		before := len(out)
		err = filepath.WalkDir(input, func(file string, entry os.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if entry.IsDir() {
				switch entry.Name() {
				case ".git", "node_modules", ".lake", "dist", "vendor":
					return filepath.SkipDir
				}
				return nil
			}
			if file != input {
				switch filepath.Ext(file) {
				case ".go", ".rb", ".ts", ".js", ".tsx", ".jsx", ".mjs":
				default:
					return nil
				}
			}
			if entry.Type()&os.ModeSymlink != 0 {
				return fmt.Errorf("シンボリックリンクを解析できません %s", file)
			}
			names, err := symbols(file, root)
			if err != nil {
				return err
			}
			base, err := filepath.Abs(dir)
			if err != nil {
				return err
			}
			rel, err := filepath.Rel(base, file)
			if err != nil {
				return err
			}
			if len(names) == 0 {
				names = []string{"?"}
			}
			for _, name := range names {
				key := filepath.ToSlash(rel) + "#" + name
				if seen[key] {
					return fmt.Errorf("操作名が重複しています %s", key)
				}
				seen[key] = true
				out = append(out, key)
			}
			return nil
		})
		if err != nil {
			return nil, err
		}
		if len(out) == before {
			return nil, fmt.Errorf("対象ファイルがありません %s", path)
		}
	}
	sort.Strings(out)
	return out, nil
}
