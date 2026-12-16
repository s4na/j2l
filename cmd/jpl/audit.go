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

	"github.com/s4na/japanese2lean/adapters/inventory"
	"github.com/s4na/japanese2lean/adapters/terraform"
	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

func problem(err error) int { fmt.Fprintln(os.Stderr, err); return 2 }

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
		case "前提", "保証", "適用", "返す":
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
			if x.Row != 0 {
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
	dir, err := os.MkdirTemp("", "jpl-model-")
	if err != nil {
		return problem(err)
	}
	defer os.RemoveAll(dir)
	file := filepath.Join(dir, "expanded.jpl")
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
	if err := f.Parse(args[2:]); err != nil || f.NArg() != 0 || *events != "" && *tf != "" {
		return usage()
	}
	p, err := framework.Load(args[1])
	if err != nil {
		return problem(err)
	}
	if p.Model != "" {
		if *events != "" || *tf != "" || args[0] == "expand" && *jsonMode {
			return usage()
		}
		return modelReport(core, p, *jsonMode, args[0] == "expand")
	}
	if args[0] == "expand" || *tf != "" && len(p.Sources) > 0 {
		return usage()
	}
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
	names, err := inventory.Scan(".", filepath.Dir(filepath.Dir(core)), paths)
	if err != nil {
		return problem(err)
	}
	for _, name := range names {
		fmt.Println(name)
	}
	return 0
}
