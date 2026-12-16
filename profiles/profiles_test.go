package profiles_test

import (
	"fmt"
	"maps"
	"os"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/internal/strictjson"
	"github.com/s4na/japanese2lean/profiles"
)

func TestProfiles(t *testing.T) {
	// One working trace for each profile, then perturb just the evidence.
	// Each change must trigger a violation, not an input error or missing data.
	cases := map[string][]string{
		"roles":      {`"user":"u3"`, `"roles":["viewer"]`, `"scopes":["team:b"]`, `"allowed":false`},
		"history":    {`"step":3`, `"after":{"v":3}`},
		"redelivery": {`"input":"other"`, `"result":"changed"`, `"commits":2`},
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
		"concurrency": {
			`"after":4`, `"committed":["b"]`, `"attempts":["b","b"]`, `"accepted":["a","a"],"committed":["a","a"],"after":6`},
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
			check := func(change string, want string) {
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
					maps.Copy(rows[0], updates)
				}
				report, err := p.Audit(rows, nil, false)
				if err != nil || report.OK() != (want == framework.Confirmed) || report.Counts[want] == 0 || (want == framework.Violation && report.Counts[framework.Unknown] > 0) {
					t.Fatalf("change %s: %v %+v", change, err, report)
				}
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
					check(fmt.Sprintf("%q:null", key), framework.Unknown)
				}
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
