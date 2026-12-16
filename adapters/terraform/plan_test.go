package terraform

import (
	"strings"
	"testing"
)

func TestPlan(t *testing.T) {
	const src = `{"format_version":"1.2","complete":true,"resource_changes":[{"type":"demo","address":"demo.a","change":{"actions":["delete","create"],"after":{"items":[{"id":1}]},"after_unknown":{"items":[{"id":true}]}}}]}`
	for _, a := range []string{`"delete","create"`, `"create","delete"`, `"delete"`} {
		rows, err := Read([]byte(strings.Replace(src, `"delete","create"`, a, 1)))
		if err != nil || len(rows) != 1 || rows[0]["deleted"] != true || rows[0]["after"].(map[string]any)["items"].([]any)[0].(map[string]any)["id"] != nil {
			t.Fatal(rows, err)
		}
	}
	for _, bad := range []string{strings.Replace(src, "1.2", "2.0", 1), strings.Replace(src, "true", "false", 1), strings.Replace(src, "create", "read", 1), src + "{}"} {
		if _, err := Read([]byte(bad)); err == nil {
			t.Fatal(bad)
		}
	}
}

func TestPlanProjection(t *testing.T) {
	const src = `{
 "format_version":"1.2","terraform_version":"1.9.0","complete":true,
 "resource_changes":[{"type":"demo","address":"demo.a","mode":"managed",
 "change":{"actions":["create"],"before":null,"after":{"items":[{"value":2,"Value":3}]},"after_unknown":{}}}]
 }`
	if rows, err := Read([]byte(src)); err != nil || len(rows) != 1 {
		t.Fatal(rows, err)
	}
	for _, change := range [][2]string{
		{`"complete":true`, `"complete":false,"complete":true`},
		{`"complete":true`, `"complete":false,"Complete":true`},
		{`"complete":true`, `"complete":null`},
		{`"value":2`, `"value":3,"value":2`},
		{`"demo.a"`, `" "`},
		{`"demo.a"`, "\"\xff\""},
	} {
		if _, err := Read([]byte(strings.Replace(src, change[0], change[1], 1))); err == nil {
			t.Errorf("accepted %q", change)
		}
	}
}
