package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestStructureLifecycle(t *testing.T) {
	if _, err := exec.LookPath("ruby"); err != nil {
		t.Skip("Ruby unavailable")
	}
	dir := t.TempDir()
	write := func(path, body string) {
		t.Helper()
		path = filepath.Join(dir, path)
		if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(body), 0600); err != nil {
			t.Fatal(err)
		}
	}
	const src = "raise 'never run'\nclass Job\n def run(x)\n  y = save(x) if ok?(x)\n  save(x)\n end\nend\n"
	const model = "仕様「例」\n操作\n結果 = 1\n保証\n結果 = 1\n"
	write("src/lib/job.rb", src)
	write("src/other.go", "package other")
	write("job.j2l", model)
	p := structurePlan{Sources: []string{"src", "src/lib/job.rb"}, Model: "job.j2l", Links: []structureLink{}}
	path := filepath.Join(dir, "plan.json")
	scan := func() structureReport {
		t.Helper()
		b, err := json.Marshal(p)
		if err != nil {
			t.Fatal(err)
		}
		write("plan.json", string(b))
		r, err := readStructure(path)
		if err != nil {
			t.Fatal(err)
		}
		return r
	}
	first := scan()
	if first.complete() || len(first.Sites) != 6 || first.Counts["method"].Total != 1 || first.Counts["branch"].Total != 1 || first.Counts["assignment"].Total != 1 || first.Counts["call"].Total != 3 || !reflect.DeepEqual(first, scan()) {
		t.Fatal(first)
	}
	p.ModelSHA256 = first.ModelSHA256
	for _, s := range first.Sites {
		if s.Status != "MISSING" || s.File != "src/lib/job.rb" {
			t.Fatal(s)
		}
		p.Links = append(p.Links, structureLink{s.ID, s.MethodSHA256, 3})
	}
	write("src/lib/job.rb", "# line shift\n"+src)
	if r := scan(); !r.complete() || *r.Counts["call"].Percent != 100 || r.Sites[0].Line != 4 {
		t.Fatal(r)
	}
	if run("", []string{"coverage", "--ruby", path}) != 0 {
		t.Fatal("complete")
	}
	write("src/added.rb", "def added; return unless ready?; end")
	if r := scan(); r.complete() || r.Counts["branch"].Covered != 1 || r.Counts["branch"].Total != 2 || *r.Counts["branch"].Percent != 50 {
		t.Fatal(r)
	}
	if run("", []string{"coverage", "--ruby", path, "--json"}) != 1 {
		t.Fatal("gap")
	}
	write("src/added.rb", "module Empty;end")
	if r := scan(); r.Unknown != 1 || r.complete() {
		t.Fatal(r)
	}
	if err := os.Remove(filepath.Join(dir, "src/added.rb")); err != nil {
		t.Fatal(err)
	}
	write("src/lib/job.rb", strings.ReplaceAll(src, "save(x)", "save(2)"))
	if r := scan(); r.complete() || r.Counts["call"].Covered != 0 || r.Sites[0].Status != "CHANGED" {
		t.Fatal(r)
	}
	write("src/lib/job.rb", strings.Replace(src, "if ok?(x)", "if ok?(x) unless done?", 1))
	if r := scan(); r.complete() || r.Counts["branch"].Total != 2 || r.Counts["branch"].Covered != 0 {
		t.Fatal(r)
	}
	write("src/lib/job.rb", "class Job; def run(x); end;end")
	if r := scan(); r.complete() || len(r.Stale) != 5 || r.Counts["branch"].Percent != nil {
		t.Fatal(r)
	}
	write("src/lib/job.rb", src)
	write("job.j2l", model+"# change")
	if r := scan(); r.complete() || r.Sites[0].Status != "MODEL_CHANGED" {
		t.Fatal(r)
	}
	write("job.j2l", model)
	p.Links[0].ModelLine = 5
	if _, err := compareStructure(p, nil, []byte(model)); err == nil {
		t.Fatal("accepted guarantee")
	}
	p.Links[0].ModelLine = 3
	p.Links = append(p.Links, p.Links[0])
	if _, err := compareStructure(p, nil, []byte(model)); err == nil {
		t.Fatal("accepted duplicate")
	}
	write("plan.json", `{"sources":["src"],"model":"job.j2l","link":[]}`)
	if run("", []string{"coverage", "--ruby", path}) != 2 {
		t.Fatal("accepted unknown key")
	}
}
