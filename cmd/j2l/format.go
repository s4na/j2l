package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func format(src string) string {
	var b strings.Builder
	indent, section := "", ""
	machine, story := false, false
	for _, raw := range strings.Split(src, "\n") {
		line := trim(raw)
		switch {
		case line == "":
			continue
		case strings.HasPrefix(line, "#"):
			b.WriteString(indent + line + "\n")
		case strings.HasPrefix(line, "ユーザーストーリー「"):
			story = true
			b.WriteString(line + "\n")
			indent = "  "
		case story:
			b.WriteString(indent + line + "\n")
		case strings.HasPrefix(line, "システム「"):
			machine = true
			b.WriteString(line + "\n")
			indent = "  "
		case machine && (strings.HasPrefix(line, "操作「") || strings.HasPrefix(line, "トランザクション「")):
			b.WriteString("\n  " + line + "\n")
			indent = "    "
		case heading(line, section):
			section = line
			b.WriteString("\n  " + line + "\n")
			indent = "    "
		case indent == "":
			b.WriteString(line + "\n")
		default:
			// Preserve whitespace within unit names.
			body, unit, ok := strings.Cut(line, "（")
			b.WriteString(indent + compact(body))
			if ok {
				b.WriteString("（" + unit)
			}
			b.WriteByte('\n')
		}
	}
	return b.String()
}

// Rename only after the complete formatted file has been written.
func replaceFile(path, src string) error {
	info, err := os.Lstat(path)
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() {
		return fmt.Errorf("%s は通常ファイルではありません", path)
	}
	f, err := os.CreateTemp(filepath.Dir(path), ".j2l-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.WriteString(src)
	if err == nil {
		err = f.Chmod(info.Mode().Perm())
	}
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

func output(core, path, src, mode string) (bool, error) {
	formatted := format(src)
	if formatted != src {
		msg, err := validate(core, formatted)
		if err != nil {
			return false, err
		}
		if msg != "" {
			return false, fmt.Errorf("整形後の構文エラー　%s", msg)
		}
	}
	switch mode {
	case "-check":
		if formatted != src {
			fmt.Println(path)
			return true, nil
		}
	case "-w":
		if formatted != src {
			return false, replaceFile(path, formatted)
		}
	default:
		_, err := fmt.Print(formatted)
		return false, err
	}
	return false, nil
}
