package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"maps"
	"os"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/s4na/j2l/profiles"
)

func discover(args []string) int {
	var save string
	if len(args) == 4 && args[0] == "--ask" && args[1] == "--save" {
		save = args[2]
		if save == "" || save == "-" {
			return usage()
		}
		args = []string{args[0], args[3]}
	}
	ask := len(args) == 2 && args[0] == "--ask"
	asJSON := len(args) == 2 && args[0] == "--json"
	if ask || asJSON {
		args = args[1:]
	}
	if len(args) != 1 || strings.HasPrefix(args[0], "--") || (ask && args[0] == "-") {
		return usage()
	}
	var data []byte
	var err error
	if args[0] == "-" {
		data, err = io.ReadAll(os.Stdin)
	} else {
		data, err = os.ReadFile(args[0])
	}
	if err != nil {
		return problem(err)
	}
	if !utf8.Valid(data) || strings.TrimSpace(string(data)) == "" {
		return problem(fmt.Errorf("UTF-8 で業務要件を記入してください"))
	}
	if asJSON {
		if err := json.NewEncoder(os.Stdout).Encode(profiles.DiscoverLines(string(data))); err != nil {
			return problem(err)
		}
		return 0
	}
	var answers io.Reader
	if ask {
		answers = os.Stdin
	}
	decisions := map[string]string{}
	if err := suggest(string(data), answers, os.Stdout, decisions); err != nil {
		return problem(err)
	}
	if save != "" {
		if err := saveDecisions(save, data, decisions); err != nil {
			return problem(err)
		}
	}
	return 0
}

type decision struct {
	profiles.Candidate
	Answer string `json:"answer"`
}

func saveDecisions(path string, source []byte, answers map[string]string) error {
	report := struct {
		SourceSHA256 string     `json:"sourceSHA256"`
		Decisions    []decision `json:"decisions"`
	}{fmt.Sprintf("%x", sha256.Sum256(source)), []decision{}}
	for _, c := range profiles.DiscoverLines(string(source)) {
		report.Decisions = append(report.Decisions, decision{c, answers[c.Profile]})
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	err = json.NewEncoder(f).Encode(report)
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		os.Remove(path)
	}
	return err
}

func suggest(source string, answers io.Reader, out io.Writer, decisions map[string]string) error {
	candidates := profiles.Discover(source)
	fmt.Fprintln(out, "検査候補です。検証はまだ実行していません。")
	if len(candidates) == 0 {
		fmt.Fprintln(out, "一致する標準検査がありません。誰が何をすると、何が起きるべきかを書いてください。")
		return nil
	}
	var scan *bufio.Scanner
	if answers != nil {
		scan = bufio.NewScanner(answers)
	}
	for _, c := range candidates {
		fmt.Fprintf(out, "\n%d行目「%s」 %s\n  試す操作　%s\n", c.Line, c.Word, c.Question, c.Scenario)
		if scan != nil {
			answer, err := askCandidate(scan, out)
			if err != nil {
				return err
			}
			decisions[c.Profile] = answer
			if answer != "はい" {
				if answer == "保留" {
					fmt.Fprintln(out, "  保留しました。業務ルールを確認してください。")
				}
				continue
			}
		}
		plan, err := profiles.Load(c.Profile)
		if err != nil {
			return err
		}
		for _, check := range plan.Checks {
			fields := slices.Sorted(maps.Keys(check.Args))
			fmt.Fprintf(out, "  検査項目　%s（%s）\n", check.Property, strings.Join(fields, "、"))
			if len(check.GroupBy) > 0 {
				label := "照合キー"
				if check.OptionalGroup {
					label = "任意の照合キー"
				}
				fmt.Fprintf(out, "  %s　%s\n", label, strings.Join(check.GroupBy, "、"))
			}
		}
		fmt.Fprintf(out, "  記録例で試す　bin/j2l audit %s --events examples/profiles/%s.json\n", c.Profile, strings.TrimPrefix(c.Profile, "std:"))
	}
	return nil
}

func askCandidate(scan *bufio.Scanner, out io.Writer) (string, error) {
	for {
		fmt.Fprint(out, "  はい / いいえ / 保留 > ")
		if !scan.Scan() {
			if err := scan.Err(); err != nil {
				return "", err
			}
			return "", fmt.Errorf("回答が途中で終了しました")
		}
		switch strings.TrimSpace(scan.Text()) {
		case "はい", "y":
			return "はい", nil
		case "いいえ", "n":
			return "いいえ", nil
		case "保留", "?":
			return "保留", nil
		default:
			fmt.Fprintln(out, "はい、いいえ、保留のどれかを入力してください。")
		}
	}
}
