package main

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func verify(core string, args []string) int {
	if len(args) < 1 || len(args) > 2 {
		return usage()
	}
	backends := []string{"tlc", "apalache", "veil"}
	if len(args) == 2 {
		switch args[1] {
		case "tlc", "apalache", "veil":
			backends = args[1:]
		case "all":
		default:
			return usage()
		}
	}
	// Verify and export the identical snapshot even if the editor saves mid-run.
	source, err := os.ReadFile(args[0])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	dir, err := os.MkdirTemp("", "jpl-verify-")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	defer os.RemoveAll(dir)
	path := filepath.Join(dir, "input.jpl")
	if err = os.WriteFile(path, source, 0600); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	model, err := exec.Command(core, "quint", path).Output()
	if err != nil {
		if e, ok := err.(*exec.ExitError); ok {
			fmt.Fprint(os.Stderr, string(e.Stderr))
		} else {
			fmt.Fprintln(os.Stderr, err)
		}
		return 2
	}
	if code := run(core, []string{"check", path}); code != 0 {
		return code
	}
	if err = os.WriteFile(filepath.Join(dir, "jpl.qnt"), model, 0600); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	bin := filepath.Join(filepath.Dir(core), "..", "adapters", "quint", "node_modules", ".bin", "quint")
	for _, backend := range backends {
		flags := []string{"verify", "jpl.qnt", "--invariant", "safe", "--backend", backend, "--verbosity", "1"}
		scope := "不変条件・事後条件"
		if backend == "apalache" {
			flags = append(flags, "--max-steps", "10")
			scope += "（最大10ステップ）"
		} else if bytes.Contains(model, []byte("temporal progress")) {
			flags = append(flags, "--temporal", "progress")
			scope += "・常にいずれ"
		}
		fmt.Printf("Quint / %s　%s\n", backend, scope)
		cmd := exec.Command(bin, flags...)
		cmd.Dir = dir
		cmd.Env = append(os.Environ(), "NO_COLOR=1", "PATH="+filepath.Dir(bin)+string(os.PathListSeparator)+os.Getenv("PATH"))
		result, err := cmd.CombinedOutput()
		fmt.Print(string(result))
		if err != nil || !strings.Contains(string(result), "[ok] No violation found") {
			if strings.Contains(string(result), "[violation]") {
				return 1
			}
			fmt.Fprintf(os.Stderr, "%s の検証を完了できませんでした（%v）。adapters/quint の npm ci と実行環境を確認してください。\n", backend, err)
			return 2
		}
	}
	return 0
}
