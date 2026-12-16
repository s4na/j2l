package framework

import (
	"os"
	"strings"
	"testing"
)

const samplePlan = `{
 "imports":["std:stdlib/base"],
 "checks":[{"operation":"*","property":"基本.上限","args":{"使用量":"stats.used","上限":"=9007199254740992"}}]
}`

func TestLoadData(t *testing.T) {
	// Filesystem and in-memory plans must resolve relative imports identically.
	const dir = "../examples/framework"
	data, err := os.ReadFile(dir + "/model.json")
	if err != nil {
		t.Fatal(err)
	}
	p, err := LoadData(data, dir)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = p.Expand(); err != nil {
		t.Fatal(err)
	}

	p, err = LoadData([]byte(samplePlan), "")
	if err != nil {
		t.Fatal(err)
	}
	// Preserve integers past the binary64 exact range and allow extra data.
	rows, err := Observations([]byte(`[
  {"operation":"記録","stats":{"used":9007199254740992,"Used":0}},
  {"operation":"記録","stats":{"used":9007199254740993,"note":null}}
 ]`))
	if err != nil {
		t.Fatal(err)
	}
	r, err := p.Audit(rows, nil, false)
	if err != nil || r.Counts[Confirmed] != 1 || r.Counts[Violation] != 1 || r.OK() {
		t.Fatal(r, err)
	}
}

func TestInvalidPlanData(t *testing.T) {
	for _, change := range [][2]string{
		{`"imports"`, `"IMPORTS"`},
		{`"checks"`, `"check":[],"checks"`},
		{`"checks"`, `"checks":[],"checks"`},
		{`"operation"`, `"op":"read","operation"`},
		{`"operation"`, `"Operation":"read","operation"`},
		{`"operation"`, `"operation":"read","oper\u0061tion"`},
		{`"使用量"`, `"使用量":"x","使用量"`},
		{`"checks"`, `"sources":null,"checks"`},
		{`"checks"`, `"sources":[" "],"checks"`},
		{`"checks"`, `"operations":["*"],"checks"`},
		{`"checks"`, `"operations":["　"],"checks"`},
		{`"*"`, `" read"`},
		{`"stats.used"`, `"stats..used"`},
		{`"stats.used"`, `".used"`},
		{`"stats.used"`, `"stats."`},
		{`"stats.used"`, `"stats. used"`},
		{`"stats.used"`, `"stats. "`},
		{`"stats.used"`, `"=2"`},
		{`"stats.used"`, "\"\xff\""},
		{`=9007199254740992`, `={\"x\":0,\"x\":1}`},
	} {
		bad := strings.Replace(samplePlan, change[0], change[1], 1)
		if _, err := LoadData([]byte(bad), ""); err == nil {
			t.Errorf("accepted %q", change)
		}
	}
}

func TestInvalidEvidence(t *testing.T) {
	for _, data := range []string{
		`null`, `[null]`, `[{}]`, `[{"operation":"*"}]`, `[{"operation":"　"}]`,
		`[{"operation":"a","operation":"b"}]`,
		`[{"operation":"a","items":[{"x":3,"\u0078":2}]}]`,
		`[{"operation":"a",}]`, `[{"operation":"a"}]{}`, `[{"operation":"a"}]x`,
		"[{\"operation\":\"\xff\"}]",
	} {
		if _, err := Observations([]byte(data)); err == nil {
			t.Errorf("accepted %q", data)
		}
	}
	p, err := LoadData([]byte(samplePlan), "")
	if err != nil {
		t.Fatal(err)
	}
	g, err := p.Guard()
	if err != nil {
		t.Fatal(err)
	}
	for _, op := range []string{"", "*", " ", " read", "read\t"} {
		row := Observation{"operation": op, "stats": map[string]any{"used": 1}}
		if _, err := p.Audit([]Observation{row}, nil, false); err == nil {
			t.Errorf("audit accepted %q", op)
		}
		if err := g.Validate(row); err == nil {
			t.Errorf("guard accepted %q", op)
		}
	}
}
