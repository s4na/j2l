package inventory

import (
	"bytes"
	_ "embed"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"unicode/utf8"
)

//go:embed ruby.rb
var ruby string

type Site struct {
	File         string `json:"file"`
	Method       string `json:"method"`
	Kind         string `json:"kind"`
	Syntax       string `json:"syntax"`
	Line         int    `json:"line"`
	Column       int    `json:"column"`
	MethodSHA256 string `json:"methodSHA256,omitempty"`
}

type rubyResult struct {
	Names []string `json:"names"`
	Sites []Site   `json:"sites"`
	Error string   `json:"error"`
}

func rubySymbols(files []string) (map[string][]string, error) {
	results, err := parseRuby(files, "")
	if err != nil {
		return nil, err
	}
	out := make(map[string][]string, len(files))
	for i, r := range results {
		out[files[i]] = r.Names
	}
	return out, nil
}

// RubySites lists syntactic sites within declared Ruby methods.
func RubySites(dir string, paths []string) ([]Site, error) {
	return rubySites(dir, paths, "sites")
}

// RubyStructure also fingerprints each enclosing method for reviewed links.
func RubyStructure(dir string, paths []string) ([]Site, error) {
	return rubySites(dir, paths, "structure")
}

func rubySites(dir string, paths []string, mode string) ([]Site, error) {
	base, err := filepath.Abs(dir)
	if err != nil {
		return nil, err
	}
	var files []string
	for _, path := range paths {
		batch, err := sourceFiles(base, []string{path})
		if err != nil {
			return nil, err
		}
		batch = slices.DeleteFunc(batch, func(f string) bool { return filepath.Ext(f) != ".rb" })
		if len(batch) == 0 && mode == "structure" {
			return nil, fmt.Errorf("Ruby のファイルがありません %s", path)
		}
		files = append(files, batch...)
	}
	if len(files) == 0 {
		return nil, fmt.Errorf("Ruby のファイルを指定してください")
	}
	slices.Sort(files)
	files = slices.Compact(files)
	results, err := parseRuby(files, mode)
	if err != nil {
		return nil, err
	}
	out := []Site{}
	for i, r := range results {
		rel, err := filepath.Rel(base, files[i])
		if err != nil {
			return nil, err
		}
		for _, site := range r.Sites {
			site.File = filepath.ToSlash(rel)
			out = append(out, site)
		}
		if len(r.Names) == 0 || slices.Contains(r.Names, "?") {
			out = append(out, Site{File: filepath.ToSlash(rel), Method: "?", Kind: "unknown"})
		}
	}
	return out, nil
}

// Send paths on stdin, avoiding both per-file interpreter startup and argv
// size limits when scanning a large Rails application.
func parseRuby(files []string, mode string) ([]rubyResult, error) {
	if len(files) == 0 {
		return nil, nil
	}
	for _, file := range files {
		if !utf8.ValidString(file) {
			return nil, fmt.Errorf("Ruby のファイル名は UTF-8 で指定してください")
		}
	}
	data, err := json.Marshal(files)
	if err != nil {
		return nil, err
	}
	cmd := exec.Command("ruby", "--disable-gems", "--disable-rubyopt", "-EUTF-8", "-e", ruby)
	if mode != "" {
		cmd.Args = append(cmd.Args, mode)
	}
	// Bundler environments can add application code to Ruby's load path.
	for _, item := range os.Environ() {
		if !strings.HasPrefix(item, "RUBYLIB=") && !strings.HasPrefix(item, "RUBYOPT=") {
			cmd.Env = append(cmd.Env, item)
		}
	}
	cmd.Stdin = bytes.NewReader(data)
	response, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("Ruby でメソッドを解析できません。Ruby と Ripper を確認してください %w", err)
	}
	var results []rubyResult
	if err = json.Unmarshal(response, &results); err != nil {
		return nil, err
	}
	if len(results) != len(files) {
		return nil, fmt.Errorf("Ruby の解析結果とファイル数が一致しません")
	}

	for i, r := range results {
		if r.Error != "" {
			return nil, fmt.Errorf("%s を解析できません。%s", files[i], r.Error)
		}
		if r.Names == nil {
			return nil, fmt.Errorf("%s の解析結果がありません", files[i])
		}

	}
	return results, nil
}
