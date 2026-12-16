package inventory

import (
	"bytes"
	_ "embed"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"unicode/utf8"
)

//go:embed ruby.rb
var ruby string

// Send paths on stdin, avoiding both per-file interpreter startup and argv
// size limits when scanning a large Rails application.
func rubySymbols(files []string) (map[string][]string, error) {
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
	var results []struct {
		Names []string `json:"names"`
		Error string   `json:"error"`
	}
	if err = json.Unmarshal(response, &results); err != nil {
		return nil, err
	}
	if len(results) != len(files) {
		return nil, fmt.Errorf("Ruby の解析結果とファイル数が一致しません")
	}
	out := make(map[string][]string, len(files))
	for i, r := range results {
		if r.Error != "" {
			return nil, fmt.Errorf("%s を解析できません。%s", files[i], r.Error)
		}
		if r.Names == nil {
			return nil, fmt.Errorf("%s の解析結果がありません", files[i])
		}
		out[files[i]] = r.Names
	}
	return out, nil
}
