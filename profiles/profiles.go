// Package profiles provides ready-to-use plans for observations collected
// by an application or a test. No application code is loaded or executed.
package profiles

import (
	"embed"
	"fmt"
	"io/fs"
	"strings"

	"github.com/s4na/japanese2lean/framework"
)

//go:embed *.json
var plans embed.FS

func Names() []string {
	names, _ := fs.Glob(plans, "*.json")
	for i, name := range names {
		names[i] = "std:" + strings.TrimSuffix(name, ".json")
	}
	return names
}

// Read returns a portable plan that can also be saved and customized.
func Read(name string) ([]byte, error) {
	id, ok := strings.CutPrefix(name, "std:")
	if ok && id != "" && !strings.Contains(id, "/") {
		if data, err := plans.ReadFile(id + ".json"); err == nil {
			return data, nil
		}
	}
	return nil, fmt.Errorf("標準の検査計画 %q がありません。jpl profiles で一覧を確認してください", name)
}

func Load(name string) (*framework.Plan, error) {
	data, err := Read(name)
	if err != nil {
		return nil, err
	}
	return framework.LoadData(data, ".")
}
