package profiles_test

import (
	"fmt"
	"maps"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/s4na/j2l/framework"
	"github.com/s4na/j2l/internal/strictjson"
	"github.com/s4na/j2l/profiles"
)

func TestProfiles(t *testing.T) {
	// One working trace for each profile, then perturb just the evidence.
	// Each change must trigger a violation, not an input error or missing data.
	cases := map[string][]string{
		"continuation": {`"actual":"menu"`, `"resumed":false`},
		"completion":   {`"elapsed":31`, `"state":"pending"`, `"elapsed":-1`},
		"preservation": {`"after":"draft-B"`},
		"recovery":     {`"actual":"busy"`, `"canRetry":false`},
		"consistency":  {`"rightResult":"pending"`, `"right":"mobile"`},
		"renewal":      {`"alreadyPaid":true`, `"cancelled":true`, `"paid":false`, `"charged":0`, `"fee":-1`},
		"checkout":     {`"quantity":3`, `"paid":false`, `"remaining":-1`, `"quantity":0`, `"quantity":-1`},
		"refund":       {`"refund":601`, `"refund":-1`, `"refunded":-1`, `"refunded":1001,"refund":0`},
		"roles":        {`"user":"u3"`, `"roles":["viewer"]`, `"scopes":["team:b"]`, `"allowed":false`},
		"history":      {`"step":3`, `"after":{"v":3}`},
		"redelivery":   {`"input":"other"`, `"result":"changed"`, `"commits":2`},
		"access": {
			`"authenticated":false`, `"owner":false`, `"now":5`, `"session":{"start":1,"end":5,"revoked":true}`},
		"tenant":   {`"tenant":"other"`, `"user":{"id":"other"}`},
		"session":  {`"revoked":[{"番号":"s","時刻":2}]`, `"issued":[]`},
		"response": {`"allowed":false`, `"fields":["body","memo"]`, `"present":false`},
		"privacy":  {`"after":"changed"`},
		"text":     {`"children":1`, `"displayed":"other"`},
		"write": {
			`"after":{"id":"b"}`, `"after":{}`, `"after":{"id":"a","role":"x"}`, `"allowedFields":[]`},
		"retry":     {`"retry":3`, `"commits":2`},
		"atomicity": {`"after":{"a":0,"b":0}`, `"success":true`},
		"integrity": {`"distinctKeys":2`, `"linkedRows":2`, `"rows":-1,"distinctKeys":-1,"linkedRows":-1`},
		"concurrency": {
			`"after":4`, `"committed":["b"]`, `"attempts":["b","b"]`, `"accepted":["a","a"],"committed":["a","a"],"after":6`},
		"security": {`"expectedShape":"other"`, `"expectedBindings":2`, `"bound":false`, `"sample":"B"`},
		"rails": {
			`"permittedFields":["body","author"]`, `"changedFields":["memo"]`, `"validAfter":false`,
			`"successResponse":false`, `"saved":false,"successResponse":false`},
		"sql": {
			`"bound":false`, `"bindings":0`, `"bindings":2`, `"sample":"B"`, `"shape":"other"`},
	}
	if len(profiles.Names()) != len(cases) {
		t.Fatal("each embedded plan needs a trace")
	}
	for name, changes := range cases {
		t.Run(name, func(t *testing.T) {
			p, err := profiles.Load("std:" + name)
			if err != nil {
				t.Fatal(err)
			}
			data, err := os.ReadFile("../examples/profiles/" + name + ".json")
			if err != nil {
				t.Fatal(err)
			}
			checkRow := func(op, change, want string) {
				t.Helper()
				rows, err := framework.Observations(data)
				if err != nil || len(rows) == 0 {
					t.Fatal(err)
				}
				if change != "" {
					var updates framework.Observation
					if err := strictjson.Decode([]byte("{"+change+"}"), &updates); err != nil {
						t.Fatal(err)
					}
					index := slices.IndexFunc(rows, func(r framework.Observation) bool {
						return op == "*" || r["operation"] == op
					})
					if index < 0 {
						t.Fatalf("no example for %s", op)
					}
					maps.Copy(rows[index], updates)
				}
				report, err := p.Audit(rows, nil, false)
				if err != nil || report.OK() != (want == framework.Confirmed) || report.Counts[want] == 0 || (want == framework.Violation && report.Counts[framework.Unknown] > 0) {
					t.Fatalf("change %s: %v %+v", change, err, report)
				}
			}
			check := func(change, want string) {
				t.Helper()
				checkRow("*", change, want)
			}
			check("", framework.Confirmed)
			for _, change := range changes {
				check(change, framework.Violation)
			}
			for _, b := range p.Checks {
				for _, path := range b.Args {
					if strings.HasPrefix(path, "first.") || strings.HasPrefix(path, "previous.") {
						continue
					}
					key, _, _ := strings.Cut(strings.TrimPrefix(path, "current."), ".")
					checkRow(b.Operation, fmt.Sprintf("%q:null", key), framework.Unknown)
				}
			}
			if name == "security" {
				checkRow("SQL", `"query":"別の検索"`, framework.Unknown)
			}
			if name == "integrity" {
				check(`"rows":0,"distinctKeys":0,"linkedRows":0`, framework.Confirmed)
			}
			if name == "rails" {
				check(`"saved":false,"successResponse":false,"changedFields":[]`, framework.Confirmed)
				checkRow("一覧", `"returnedIds":["a","other"]`, framework.Violation)
				checkRow("一覧", `"fields":["id","body","memo"]`, framework.Violation)
				checkRow("一覧", `"queries":4`, framework.Violation)
				checkRow("一覧", `"queries":-1`, framework.Violation)
				checkRow("一覧", `"returnedIds":[],"fields":[]`, framework.Confirmed)
				checkRow("一覧", `"returnedIds":[""]`, framework.Unknown)
			}
			if name == "roles" {
				check(`"user":" "`, framework.Unknown)
				check(`"scopes":["org:a",""]`, framework.Unknown)
				check(`"roles":[" "]`, framework.Unknown)
				check(`"grants":[{"利用者":"u1","範囲":"org:a","役割":""}]`, framework.Unknown)
				check(`"grants":[],"allowed":false`, framework.Confirmed)
			}
			if name == "concurrency" {
				check(`"attempts":[" ","b"]`, framework.Unknown)
			}
		})
	}
}

func TestSecurityOutput(t *testing.T) {
	plan, err := profiles.Load("std:security")
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("../examples/profiles/security.json")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name, operation string
		change          framework.Observation
		violation       string
	}{
		{"委任先に返す", "応答", framework.Observation{"owner": false, "delegated": true}, ""},
		{"権限のない人には返さない", "応答", framework.Observation{"owner": false, "allowed": false, "present": false, "fields": []any{}}, ""},
		{"未認証で許可", "応答", framework.Observation{"authenticated": false}, "Web.保護対象の操作"},
		{"本人でも委任先でもない人に許可", "応答", framework.Observation{"owner": false}, "Web.保護対象の操作"},
		{"拒否したのに返す", "応答", framework.Observation{"allowed": false}, "出力.閲覧範囲"},
		{"非公開のメモも返す", "応答", framework.Observation{"fields": []any{"id", "title", "memo"}}, "出力.閲覧範囲"},
		{"タグを文字として表示", "テキスト表示", framework.Observation{"expected": "<b>注文</b>", "displayed": "<b>注文</b>"}, ""},
		{"文字列が同じでも子要素がある", "テキスト表示", framework.Observation{"children": 1}, "出力.テキスト表示"},
		{"子要素がなくても文字列が違う", "テキスト表示", framework.Observation{"displayed": "別の注文"}, "出力.テキスト表示"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rows, err := framework.Observations(data)
			if err != nil {
				t.Fatal(err)
			}
			i := slices.IndexFunc(rows, func(r framework.Observation) bool { return r["operation"] == tc.operation })
			if i < 0 {
				t.Fatalf("no example for %s", tc.operation)
			}
			maps.Copy(rows[i], tc.change)
			report, err := plan.Audit(rows, nil, false)
			if err != nil || report.OK() != (tc.violation == "") || report.Counts[framework.Unknown] != 0 {
				t.Fatalf("audit: %v, %+v", err, report)
			}
			if tc.violation == "" {
				return
			}
			found := slices.ContainsFunc(report.Results, func(r framework.Result) bool {
				return r.Status == framework.Violation && r.Row == i+1 && r.Property == tc.violation
			})
			if !found || report.Counts[framework.Violation] != 1 {
				t.Fatalf("expected only %s at row %d, got %+v", tc.violation, i+1, report.Results)
			}
		})
	}
}
