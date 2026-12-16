// Package terraform projects the documented Terraform plan JSON, not HCL.
// It does not execute terraform, contact a provider, or log plan values.
package terraform

import (
	"fmt"
	"regexp"
	"slices"
	"strings"

	"github.com/s4na/japanese2lean/internal/strictjson"
)

func mask(value, unknown any) any {
	switch u := unknown.(type) {
	case nil:
		return value
	case bool:
		if !u {
			return value
		}
	case map[string]any:
		if m, ok := value.(map[string]any); ok {
			for k, sub := range u {
				m[k] = mask(m[k], sub)
			}
			return m
		}
	case []any:
		if a, ok := value.([]any); ok && len(a) == len(u) {
			for i, item := range u {
				a[i] = mask(a[i], item)
			}
			return a
		}
	}
	return nil
}

var version = regexp.MustCompile(`^1\.[0-9]+$`)

func Read(data []byte) ([]map[string]any, error) {
	var p struct {
		Format   string `json:"format_version"`
		Complete *bool  `json:"complete"`
		Errored  bool   `json:"errored"`
		Changes  []struct {
			Address string `json:"address"`
			Type    string `json:"type"`
			Change  struct {
				Actions []string `json:"actions"`
				Before  any      `json:"before"`
				After   any      `json:"after"`
				Unknown any      `json:"after_unknown"`
			} `json:"change"`
		} `json:"resource_changes"`
	}
	if strictjson.Project(data, &p) != nil || !version.MatchString(p.Format) || p.Errored || p.Complete != nil && !*p.Complete || p.Changes == nil {
		return nil, fmt.Errorf("不完全または未対応の Terraform plan JSON です")
	}
	var rows []map[string]any
	for i, r := range p.Changes {
		a := r.Change.Actions
		if len(a) == 0 || r.Address == "" || r.Type == "" || strings.TrimSpace(r.Address) != r.Address || strings.TrimSpace(r.Type) != r.Type {
			return nil, fmt.Errorf("%d件目の変更情報が不足しています", i+1)
		}
		if len(a) > 1 && !slices.Equal(a, []string{"create", "delete"}) && !slices.Equal(a, []string{"delete", "create"}) {
			return nil, fmt.Errorf("%d件目の操作の組み合わせは未対応です", i+1)
		}
		deleted, changed := false, false
		for _, action := range a {
			switch action {
			case "delete":
				deleted = true
				changed = true
			case "update", "create":
				changed = true
			case "no-op", "read":
			default:
				return nil, fmt.Errorf("%d件目の操作は未対応です", i+1)
			}
		}
		rows = append(rows, map[string]any{"operation": r.Address, "type": r.Type, "actions": toValues(a), "deleted": deleted, "changed": changed, "before": r.Change.Before, "after": mask(r.Change.After, r.Change.Unknown)})
	}
	return rows, nil
}
func toValues(items []string) []any {
	out := make([]any, len(items))
	for i, v := range items {
		out[i] = v
	}
	return out
}
