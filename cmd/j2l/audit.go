package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"

	"github.com/s4na/j2l/adapters/inventory"
	"github.com/s4na/j2l/adapters/terraform"
	"github.com/s4na/j2l/framework"
	"github.com/s4na/j2l/kernel"
	"github.com/s4na/j2l/libraries"
	"github.com/s4na/j2l/profiles"
)

func problem(err error) int { fmt.Fprintln(os.Stderr, err); return 2 }

func profileCatalog(args []string) int {
	switch len(args) {
	case 0:
		for _, name := range profiles.Names() {
			p, err := profiles.Load(name)
			if err != nil {
				return problem(err)
			}
			var properties []string
			for _, b := range p.Checks {
				properties = append(properties, b.Property)
			}
			fmt.Printf("%s  %s\n", name, strings.Join(properties, "、"))
		}
	case 1:
		data, err := profiles.Read(args[0])
		if err != nil {
			return problem(err)
		}
		fmt.Print(string(data))
	default:
		return usage()
	}
	return 0
}

func catalog(paths []string) int {
	if len(paths) == 0 {
		paths = libraries.Names()
	}
	lib, err := kernel.Load(paths, libraries.Read)
	if err != nil {
		return problem(err)
	}
	names := make([]string, 0, len(lib))
	for name := range lib {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		c := lib[name]
		var args []string
		for _, p := range c.Params {
			args = append(args, p.Name+" "+p.Type)
		}
		fmt.Printf("%s(%s)\n", name, strings.Join(args, ", "))
		for _, r := range c.Rules {
			fmt.Printf("  %s %s (%s)\n", r.Kind, r.Text, r.Location)
		}
	}
	return 0
}

func libraryFile(path, src, mode string) int {
	if _, err := kernel.Load([]string{path}, libraries.Read); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	if mode == "lint" {
		return 0
	}
	var out strings.Builder
	for _, line := range strings.Split(strings.TrimRight(src, "\r\n"), "\n") {
		l := strings.TrimSpace(line)
		key, _, _ := strings.Cut(l, " ")
		switch key {
		case "前提", "保証", "適用", "返す", "属性", "制約":
			out.WriteString("  ")
		}
		out.WriteString(l + "\n")
	}
	formatted := out.String()
	if mode == "stdout" {
		fmt.Print(formatted)
		return 0
	}
	if src == formatted {
		return 0
	}
	if mode == "-check" {
		fmt.Println(path)
		return 1
	}
	if err := replaceFile(path, formatted); err != nil {
		return problem(err)
	}
	return 0
}

func showReport(r framework.Report, asJSON bool) int {
	if asJSON {
		if err := json.NewEncoder(os.Stdout).Encode(r); err != nil {
			return problem(err)
		}
	} else {
		for _, x := range r.Results {
			fmt.Printf("%s　%s　%s", x.Status, x.Operation, x.Property)
			if x.Baseline != 0 {
				fmt.Printf("（%d件目と%d件目）", x.Baseline, x.Row)
			} else if x.Row != 0 {
				fmt.Printf("（%d件目）", x.Row)
			}
			if x.Reason != "" {
				fmt.Print("　", x.Reason)
			}
			fmt.Println()
			for _, f := range x.Findings {
				fmt.Printf("  %s %s (%s)\n", f.Kind, f.Expression, f.Location)
			}
		}
		fmt.Printf("対象 %d　対応付け %d　全条件を確認 %d　違反 %d　未確認 %d\n", r.Total, r.Bound, r.Checked, r.Counts[framework.Violation], r.Counts[framework.Unknown])
	}
	if !r.OK() {
		return 1
	}
	return 0
}

func modelReport(core string, p *framework.Plan, asJSON bool, expand bool) int {
	src, err := p.Expand()
	if err != nil {
		return problem(err)
	}
	if msg, e := validate(core, src); e != nil {
		return problem(e)
	} else if msg != "" {
		return problem(errors.New(msg))
	}
	if expand {
		fmt.Print(src)
		return 0
	}
	dir, err := os.MkdirTemp("", "j2l-model-")
	if err != nil {
		return problem(err)
	}
	defer os.RemoveAll(dir)
	file := filepath.Join(dir, "expanded.j2l")
	if err = os.WriteFile(file, []byte(src), 0600); err != nil {
		return problem(err)
	}
	data, err := exec.Command(core, "check", file).CombinedOutput()
	status := framework.Proved
	if err != nil {
		var exit *exec.ExitError
		if !errors.As(err, &exit) || exit.ExitCode() != 1 {
			return problem(fmt.Errorf("%v %s", err, data))
		}
		status = framework.Unknown
		if bytes.Contains(data, []byte("反例あり")) {
			status = framework.Violation
		}
	}
	// The inductive proof is joint, so a failure cannot be assigned to every
	// individual property. Report the whole model as a single obligation.
	item := framework.Result{Operation: p.Model, Status: status, Reason: strings.TrimSpace(string(data))}
	r := framework.Report{Total: 1, Bound: 1, Counts: map[string]int{status: 1}, Results: []framework.Result{item}}
	if status == framework.Proved {
		r.Checked = 1
	}
	return showReport(r, asJSON)
}

func audit(core string, args []string) int {
	root := filepath.Dir(filepath.Dir(core))
	f := flag.NewFlagSet("audit", flag.ContinueOnError)
	jsonMode := f.Bool("json", false, "JSON 形式で表示する")
	events := f.String("events", "", "実行記録の JSON ファイル（標準入力は -）")
	tf := f.String("terraform", "", "Terraform plan JSON ファイル")
	var required, paths []string
	add := func(dst *[]string) func(string) error {
		return func(value string) error {
			if value == "" || strings.TrimSpace(value) != value || value == "*" {
				return errors.New("空欄や * は指定できません")
			}
			*dst = append(*dst, value)
			return nil
		}
	}
	f.Func("require", "必ず記録する操作名（複数指定可）", add(&required))
	f.Func("source", "関数を抽出するパス（標準の検査計画のみ、複数指定可）", add(&paths))
	if err := f.Parse(args[2:]); err != nil || f.NArg() != 0 || *events != "" && *tf != "" {
		return usage()
	}
	load := framework.Load
	if strings.HasPrefix(args[1], "std:") {
		if *tf != "" || args[0] == "expand" {
			return problem(errors.New("標準の検査計画には --events で実行記録を渡してください"))
		}
		load = profiles.Load
	} else if filepath.Ext(args[1]) == ".j2llib" {
		if *tf != "" || args[0] == "expand" || len(paths) > 0 {
			return problem(errors.New("概念の照合には audit FILE.j2llib --events FILE を使ってください"))
		}
		load = framework.LoadConcepts
	} else if len(paths) > 0 {
		return problem(errors.New("ファイルで指定する検査計画には sources を記入してください"))
	}
	p, err := load(args[1])
	if err != nil {
		return problem(err)
	}
	if p.Model != "" {
		if len(required) > 0 {
			return usage()
		}
		if *events != "" || *tf != "" || args[0] == "expand" && *jsonMode {
			return usage()
		}
		return modelReport(core, p, *jsonMode, args[0] == "expand")
	}
	if args[0] == "expand" || *tf != "" && len(p.Sources) > 0 {
		return usage()
	}
	p.Operations = append(p.Operations, required...)
	p.Sources = append(p.Sources, paths...)
	sources, err := inventory.Scan(filepath.Dir(args[1]), root, p.Sources)
	if err != nil {
		return problem(err)
	}
	var rows []framework.Observation
	file := *events
	if *tf != "" {
		file = *tf
	}
	if file != "" {
		var data []byte
		if file == "-" {
			data, err = io.ReadAll(os.Stdin)
		} else {
			data, err = os.ReadFile(file)
		}
		if err != nil {
			return problem(err)
		}
		if *tf != "" {
			changes, e := terraform.Read(data)
			if e != nil {
				return problem(e)
			}
			for _, v := range changes {
				rows = append(rows, framework.Observation(v))
			}
		} else {
			rows, err = framework.Observations(data)
			if err != nil {
				return problem(err)
			}
		}
	}
	r, err := p.Audit(rows, sources, *tf != "")
	if err != nil {
		return problem(err)
	}
	return showReport(r, *jsonMode)
}

func inventoryCLI(core string, paths []string) int {
	if paths[0] == "--ruby-sites" {
		if len(paths) < 2 {
			return usage()
		}
		sites, err := inventory.RubySites(".", paths[1:])
		if err != nil {
			return problem(err)
		}
		if err = json.NewEncoder(os.Stdout).Encode(sites); err != nil {
			return problem(err)
		}
		return 0
	}
	names, err := inventory.Scan(".", filepath.Dir(filepath.Dir(core)), paths)
	if err != nil {
		return problem(err)
	}
	for _, name := range names {
		fmt.Println(name)
	}
	return 0
}
