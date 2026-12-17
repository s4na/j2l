package inventory

import (
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func rubyTree(t *testing.T, files map[string]string) string {
	t.Helper()
	if _, err := exec.LookPath("ruby"); err != nil {
		t.Skip("Ruby is not available")
	}
	dir := t.TempDir()
	for name, body := range files {
		file := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(file), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(file, []byte(body), 0600); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

func TestRubyScan(t *testing.T) {
	dir := rubyTree(t, map[string]string{
		"app/models/report.rb": `raise "application code must never run"
module Team
  class Metrics::Report
    def visible?; end
    def self.find; end
    class << self
      def visible?; end
    end
  end
  class ::Totals
    def count; end
  end
end`,
		"app/controllers/list.rb": `class List
  def index; end
  # def ignored; end
  def object.dynamic; end
end`,
		"app/vendor/skip.rb": `invalid (`,
		"app/empty.rb":       "module Empty; end",
		"app/task.go":        "package task\nfunc Run() {}",
		"shadow/json.rb":     `raise "project must not shadow JSON"`,
		"shadow/ripper.rb":   `raise "project must not shadow Ripper"`,
		"名前 with spaces.rb": `def 実行; end
def Sample.refresh; end`,
	})
	// The scan should not pick up local application initializers from Bundler.
	t.Setenv("RUBYOPT", "-rinventory_nonexistent_initializer")
	t.Setenv("RUBYLIB", filepath.Join(dir, "shadow"))
	got, err := Scan(dir, "", []string{"app", "名前 with spaces.rb"})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{
		"app/controllers/list.rb#?",
		"app/controllers/list.rb#List#index",
		"app/empty.rb#?",
		"app/models/report.rb#Team::Metrics::Report#visible?",
		"app/models/report.rb#Team::Metrics::Report.find",
		"app/models/report.rb#Team::Metrics::Report.visible?",
		"app/models/report.rb#Totals#count",
		"app/task.go#Run",
		"名前 with spaces.rb#Sample.refresh",
		"名前 with spaces.rb#実行",
	}
	if !slices.Equal(got, want) {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestRubyNamedReceivers(t *testing.T) {
	dir := rubyTree(t, map[string]string{
		"receivers.rb": `module A
  class B
    def B.foo; end
    def self.foo; end
    def (self).bar; end
    class << (self)
      def baz; end
    end
  end
  def (A::B).build; end
  def (::Global).reset; end
  class << A
    def count; end
  end
end
class << (Sample)
  def refresh; end
end`,
		"ambiguous.rb": `module A
  def self.known; end
  def Other.unknown; end
end`,
	})
	got, err := Scan(dir, "", []string{"."})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{
		"ambiguous.rb#?",
		"ambiguous.rb#A.known",
		"receivers.rb#A.count",
		"receivers.rb#A::B.bar",
		"receivers.rb#A::B.baz",
		"receivers.rb#A::B.build",
		"receivers.rb#A::B.foo@3:11",
		"receivers.rb#A::B.foo@4:14",
		"receivers.rb#Global.reset",
		"receivers.rb#Sample.refresh",
	}
	if !slices.Equal(got, want) {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestRubyRepeatedDefinitions(t *testing.T) {
	dir := rubyTree(t, map[string]string{
		"service.rb": `class Service
  def save; end; def save; end
  def self.fetch; end
  class << self
    def fetch; end
  end
end`,
	})
	got, err := Scan(dir, "", []string{"service.rb"})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{
		"service.rb#Service#save@2:22",
		"service.rb#Service#save@2:7",
		"service.rb#Service.fetch@3:12",
		"service.rb#Service.fetch@5:9",
	}
	if !slices.Equal(got, want) {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestRubyScanFailsWithoutPartialResults(t *testing.T) {
	dir := rubyTree(t, map[string]string{
		"a.rb":      "def ok; end\n",
		"broken.rb": "class Invalid; def unfinished(; end\n",
		"c.rb":      "def also_ok; end\n",
	})
	got, err := Scan(dir, "", []string{"."})
	if err == nil || !strings.Contains(err.Error(), "broken.rb") || len(got) != 0 {
		t.Fatalf("got %v, %v", got, err)
	}
}

func TestRubySites(t *testing.T) {
	dir := rubyTree(t, map[string]string{"a.rb": `class Example
  def login(ok)
    session[:user] = lookup() if ok
    ok ? redirect() : render()
  end
end
raise "not executed"
`, "b.rb": "# empty"})
	sites, err := RubySites(dir, []string{".", "a.rb"})
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, site := range sites {
		if site.Kind != "unknown" && (site.Method != "Example#login" || site.File != "a.rb" || site.Line < 2 || site.Column < 1) {
			t.Fatal(site)
		}
		got = append(got, site.Kind)
	}
	if strings.Join(got, ",") != "method,branch,assignment,call,call,branch,call,call,unknown" {
		t.Fatal(sites)
	}
}

func TestPostfixLoopConditions(t *testing.T) {
	dir := rubyTree(t, map[string]string{"loops.rb": "def run\n  tick while ready?\n  tick until done?\nend\n"})
	sites, err := RubySites(dir, []string{"loops.rb"})
	if err != nil {
		t.Fatal(err)
	}
	var lines []int
	for _, site := range sites {
		if site.Kind == "branch" {
			if site.Column != 14 {
				t.Fatal(site)
			}
			lines = append(lines, site.Line)
		}
	}
	if len(lines) != 2 || lines[0] != 2 || lines[1] != 3 {
		t.Fatal(sites)
	}
}

func TestRubyDefaultExpressions(t *testing.T) {
	dir := rubyTree(t, map[string]string{"defaults.rb": `class Example
  def run(ok = ready? ? start : stop); end
  def self.run(ok: ready? ? start : stop); end
end`})
	sites, err := RubySites(dir, []string{"defaults.rb"})
	if err != nil {
		t.Fatal(err)
	}
	for line, method := range map[int]string{2: "Example#run", 3: "Example.run"} {
		var kinds []string
		for _, site := range sites {
			if site.Method == method && site.Line == line {
				kinds = append(kinds, site.Kind)
			}
		}
		if strings.Join(kinds, ",") != "method,branch,call,call,call" {
			t.Fatal(sites)
		}
	}
}

func TestRubyDelegationSites(t *testing.T) {
	dir := rubyTree(t, map[string]string{"delegate.rb": `def run(value)
  super(value)
  super
  yield(value)
  yield
  value[0]
end`})
	sites, err := RubySites(dir, []string{"delegate.rb"})
	if err != nil {
		t.Fatal(err)
	}
	var calls []string
	for _, site := range sites {
		if site.Kind == "call" && site.Method == "run" {
			calls = append(calls, site.Syntax)
		}
	}
	if strings.Join(calls, ",") != "super,zsuper,yield,yield0,aref" {
		t.Fatal(sites)
	}
}
