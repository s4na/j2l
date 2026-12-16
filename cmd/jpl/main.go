package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode/utf8"
)

func main() {
	exe, err := os.Executable()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	os.Exit(run(filepath.Join(filepath.Dir(exe), "jpl-core"), os.Args[1:]))
}

func usage() int {
	fmt.Fprintln(os.Stderr, "使い方  jpl (check|html) FILE | jpl lint FILE...")
	return 2
}

func run(core string, args []string) int {
	if len(args) < 2 {
		return usage()
	}
	switch args[0] {
	case "check", "html":
		cmd := exec.Command(core, args...)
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
		return process(core, args[1:])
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

func process(core string, paths []string) int {
	status := 0
	for _, path := range paths {
		data, err := os.ReadFile(path)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			status = 2
			continue
		}
		src := string(data)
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
		for _, issue := range lint(src) {
			fmt.Fprintf(os.Stderr, "%s:%s\n", path, issue)
			status = max(status, 1)
		}
	}
	return status
}
