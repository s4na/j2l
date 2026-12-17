package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/s4na/j2l/internal/strictjson"
)

func main() {
	exe, err := os.Executable()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	os.Exit(run(filepath.Join(filepath.Dir(exe), "j2l-core"), os.Args[1:]))
}

func usage() int {
	fmt.Fprintln(os.Stderr, generalHelp)
	return 2
}

func run(core string, args []string) int {
	isHelp := func(arg string) bool { return arg == "-h" || arg == "--help" }
	if len(args) == 1 && (isHelp(args[0]) || args[0] == "help") {
		fmt.Println(generalHelp)
		return 0
	}
	if len(args) == 2 && ((args[0] == "explore" && isHelp(args[1])) ||
		(args[0] == "help" && args[1] == "explore")) {
		fmt.Println(exploreHelp)
		return 0
	}
	if len(args) > 0 && args[0] == "profiles" {
		return profileCatalog(args[1:])
	}
	if len(args) > 0 && args[0] == "libraries" {
		return catalog(args[1:])
	}
	if len(args) < 2 {
		return usage()
	}
	switch args[0] {
	case "discover":
		return discover(args[1:])
	case "audit", "expand":
		return audit(core, args)
	case "inventory":
		return inventoryCLI(core, args[1:])
	case "coverage":
		return coverageCLI(core, args[1:])
	case "verify":
		return verify(core, args[1:])
	case "story", "assess", "check", "mutate", "html", "cases", "explore", "quint", "induct", "replay", "refine", "refine-http":
		var input []byte
		if args[0] == "refine-http" {
			if len(args) != 3 {
				return usage()
			}
			// Reject ambiguous JSON before Lean decodes objects into maps. Preserve
			// number literals and never print decoder excerpts from an HTTP body.
			var parts [][]byte
			for _, path := range args[1:] {
				raw, err := os.ReadFile(path)
				var doc any
				if err != nil || strictjson.Decode(raw, &doc) != nil {
					fmt.Fprintln(os.Stderr, "HTTP の仕様と記録には重複キーのない JSON ファイルを指定してください")
					return 2
				}
				parts = append(parts, raw)
			}
			input = append(append([]byte{'['}, bytes.Join(parts, []byte{','})...), ']')
			args = args[:1]
		} else if args[0] == "story" || args[0] == "replay" || args[0] == "refine" || (args[0] == "assess" && len(args) != 2) {
			if len(args) != 3 {
				return usage()
			}
			var data []byte
			var err error
			if args[0] == "story" && args[2] == "-" {
				data, err = io.ReadAll(os.Stdin)
			} else {
				data, err = os.ReadFile(args[2])
			}
			if err == nil {
				var row any
				err = strictjson.Decode(data, &row)
			}
			if err != nil {
				fmt.Fprintln(os.Stderr, err)
				return 2
			}
			input = data
			args = args[:2]
		}
		cmd := exec.Command(core, args...)
		cmd.Stdin = bytes.NewReader(input)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			var exit *exec.ExitError
			if errors.As(err, &exit) && exit.ExitCode() == 1 {
				return 1
			}
			if exit == nil {
				fmt.Fprintln(os.Stderr, err)
			}
			return 2
		}
		return 0
	case "lint":
		return process(core, args[1:], "lint")
	case "fmt":
		files := args[1:]
		mode := "stdout"
		if files[0] == "-check" || files[0] == "-w" {
			mode, files = files[0], files[1:]
		}
		if len(files) == 0 || (mode == "stdout" && len(files) != 1) {
			return usage()
		}
		for _, file := range files {
			if strings.HasPrefix(file, "-") {
				return usage()
			}
		}
		return process(core, files, mode)
	default:
		return usage()
	}
}

func validate(core, src string) (string, error) {
	if !utf8.ValidString(src) {
		return "UTF-8 で保存してください", nil
	}
	cmd := exec.Command(core, "parse")
	cmd.Stdin = strings.NewReader(src)
	out, err := cmd.CombinedOutput()
	var exit *exec.ExitError
	if errors.As(err, &exit) && exit.ExitCode() == 1 && len(out) > 0 {
		return strings.TrimSpace(string(out)), nil
	}
	return "", err
}

func process(core string, paths []string, mode string) int {
	status := 0
	for _, path := range paths {
		data, err := os.ReadFile(path)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			status = 2
			continue
		}
		src := string(data)
		if filepath.Ext(path) == ".j2llib" {
			status = max(status, libraryFile(path, src, mode))
			continue
		}
		msg, err := validate(core, src)
		if err != nil {
			fmt.Fprintf(os.Stderr, "%s: %v\n", path, err)
			status = 2
			continue
		}
		if msg != "" {
			fmt.Fprintf(os.Stderr, "%s: %s\n", path, msg)
			status = max(status, 1)
			continue
		}
		if mode != "lint" {
			changed, err := output(core, path, src, mode)
			if err != nil {
				fmt.Fprintf(os.Stderr, "%s: %v\n", path, err)
				status = 2
			}
			if changed {
				status = max(status, 1)
			}
			continue
		}
		for _, issue := range lint(src) {
			fmt.Fprintf(os.Stderr, "%s:%s\n", path, issue)
			status = max(status, 1)
		}
	}
	return status
}
