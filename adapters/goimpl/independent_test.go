package goimpl_test

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/internal/strictjson"
)

// Deliberately bypass the mapping and compare both sides to a third source.
// Pointers distinguish zero and false from missing observations.
type independentCases struct {
	Renewal []struct {
		Cancelled   *bool  `json:"cancelled"`
		AlreadyPaid *bool  `json:"alreadyPaid"`
		Paid        *bool  `json:"paid"`
		Want        *int64 `json:"want"`
	} `json:"renewal"`
	Checkout []struct {
		Stock    *int64 `json:"stock"`
		Quantity *int64 `json:"quantity"`
		Paid     *bool  `json:"paid"`
		Want     *int64 `json:"want"`
	} `json:"checkout"`
}

func flag(b bool) string {
	if b {
		return "1"
	}
	return "0"
}

type independentRow struct {
	args      string
	want, got int64
}

func compareIndependent(t *testing.T, spec, action string, names []string, rows []independentRow, hints []string) {
	t.Helper()
	args := append([]string{"cases", spec, action}, hints...)
	data, err := exec.Command("../../bin/jpl", args...).Output()
	if err != nil {
		t.Fatal(err)
	}
	var suite struct {
		Inputs []struct{ Name string }
		Cases  []struct {
			Args     []string
			Expected string
		}
	}
	if err := json.Unmarshal(data, &suite); err != nil {
		t.Fatal(err)
	}
	var actual []string
	for _, input := range suite.Inputs {
		actual = append(actual, input.Name)
	}
	if !slices.Equal(actual, names) {
		t.Fatalf("入力の順番を確認してください %v", actual)
	}
	model := map[string]string{}
	for _, row := range suite.Cases {
		model[strings.Join(row.Args, ",")] = row.Expected
	}
	seen := map[string]bool{}
	for _, r := range rows {
		if seen[r.args] {
			t.Fatalf("入力の重複 %s", r.args)
		}
		seen[r.args] = true
		expected, ok := model[r.args]
		if !ok {
			t.Fatalf("仕様で未確認の入力 %s", r.args)
		}
		if expected != strconv.FormatInt(r.want, 10) || r.want != r.got {
			t.Errorf("%s [%s] 独立した期待値 %d、仕様 %s、実装 %d", action, r.args, r.want, expected, r.got)
		}
	}
	t.Logf("独立した入力 %d 件", len(seen))
}

func TestIndependentExamples(t *testing.T) {
	data, err := os.ReadFile("../../independent/cases.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases independentCases
	if err := strictjson.Decode(data, &cases); err != nil {
		t.Fatal(err)
	}
	t.Run("更新", func(t *testing.T) {
		if len(cases.Renewal) != 8 {
			t.Fatal("更新の全8通りが必要です")
		}
		var rows []independentRow
		for _, c := range cases.Renewal {
			if c.Cancelled == nil || c.AlreadyPaid == nil || c.Paid == nil || c.Want == nil {
				t.Fatal("更新の入力または期待値がありません")
			}
			key := strings.Join([]string{flag(*c.Cancelled), flag(*c.AlreadyPaid), flag(*c.Paid)}, ",")
			rows = append(rows, independentRow{key, *c.Want, renewal(*c.Paid, *c.Cancelled, *c.AlreadyPaid)})
		}
		compareIndependent(t, "../../examples/サブスク更新.jpl", "今回の入金額", []string{"解約済み", "今月分の入金済み", "決済成功"}, rows, nil)
	})
	t.Run("購入", func(t *testing.T) {
		if len(cases.Checkout) == 0 {
			t.Fatal("購入の記録がありません")
		}
		var rows []independentRow
		var hints []string
		for _, c := range cases.Checkout {
			if c.Stock == nil || c.Quantity == nil || c.Paid == nil || c.Want == nil {
				t.Fatal("購入の入力または期待値がありません")
			}
			key := fmt.Sprintf("%d,%d,%s", *c.Stock, *c.Quantity, flag(*c.Paid))
			hints = append(hints, strconv.FormatInt(*c.Stock, 10), strconv.FormatInt(*c.Quantity, 10))
			rows = append(rows, independentRow{key, *c.Want, checkout(*c.Quantity, *c.Stock, *c.Paid)})
		}
		compareIndependent(t, "../../examples/商品購入.jpl", "注文後の在庫数", []string{"在庫数", "注文数", "決済成功"}, rows, hints)
	})
}
