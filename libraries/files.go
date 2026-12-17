// Package libraries distributes plain-text contracts with the CLI.
package libraries

import (
	"embed"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

//go:embed */*.j2llib
var builtin embed.FS

func Read(from, path string) (string, string, error) {
	if name, ok := strings.CutPrefix(path, "std:"); ok {
		if !fs.ValidPath(name) {
			return "", "", fmt.Errorf("ライブラリ名を確認してください")
		}
		switch name {
		case "commerce/sales", "infrastructure/cloud":
			return "", "", fmt.Errorf("%s は利用例に移しました。examples/framework/%s.j2llib をコピーし、読み込み元からの相対パスで指定してください", path, filepath.Base(name))
		}
		data, err := builtin.ReadFile(name + ".j2llib")
		return path, string(data), err
	}
	if strings.HasPrefix(from, "std:") {
		return "", "", fmt.Errorf("組み込みライブラリからの外部参照です")
	}
	if !filepath.IsAbs(path) {
		path = filepath.Join(filepath.Dir(from), path)
	}
	id, err := filepath.Abs(path)
	if err != nil {
		return "", "", err
	}
	data, err := os.ReadFile(id)
	return id, string(data), err
}

func Names() []string {
	files, _ := fs.Glob(builtin, "*/*.j2llib")
	for i, file := range files {
		files[i] = "std:" + strings.TrimSuffix(file, ".j2llib")
	}
	return files
}
