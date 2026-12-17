package goimpl_test

import (
	"context"
	"encoding/json"
	"os"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/adapters/goimpl"
)

func renewal(paid, cancelled, alreadyPaid bool) int64 {
	if cancelled || alreadyPaid || !paid {
		return 0
	}
	return 980
}

func checkout(quantity, stock int64, paid bool) int64 {
	if !paid || quantity <= 0 || quantity > stock {
		return stock
	}
	return stock - quantity
}

func TestRenewal(t *testing.T) {
	for _, tc := range []struct {
		name                         string
		paid, cancelled, alreadyPaid bool
		want                         int64
	}{
		{"更新成功", true, false, false, 980},
		{"解約後", true, true, false, 0},
		{"同月の再処理", true, false, true, 0},
		{"決済失敗", false, false, false, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := renewal(tc.paid, tc.cancelled, tc.alreadyPaid); got != tc.want {
				t.Fatalf("期待値 %d、実測値 %d", tc.want, got)
			}
		})
	}
}

func TestCheckout(t *testing.T) {
	for _, tc := range []struct {
		name            string
		quantity, stock int64
		paid            bool
		want            int64
	}{
		{"通常購入", 2, 5, true, 3},
		{"在庫ちょうど", 5, 5, true, 0},
		{"在庫不足", 6, 5, true, 5},
		{"売り切れ", 1, 0, true, 0},
		{"注文数ゼロ", 0, 5, true, 5},
		{"負の注文数", -1, 5, true, 5},
		{"決済失敗", 2, 5, false, 5},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := checkout(tc.quantity, tc.stock, tc.paid); got != tc.want {
				t.Fatalf("期待値 %d、実測値 %d", tc.want, got)
			}
		})
	}
}

// Deliberate defects. A mapping or parser error must not count as detection.
func duplicateCharge(paid, cancelled, alreadyPaid bool) int64 {
	return renewal(paid, cancelled, false)
}

func oversell(quantity, stock int64, paid bool) int64 {
	if paid && quantity > 0 {
		return stock - quantity
	}
	return stock
}

func TestCommerceMapped(t *testing.T) {
	for _, tc := range []struct {
		name, spec, table string
		fn                any
		defect, wantError string
	}{
		{"更新", "サブスク更新", "renewal", renewal, "", ""},
		{"購入", "商品購入", "checkout", checkout, "", ""},
		{"二重課金", "サブスク更新", "renewal", duplicateCharge, "duplicateCharge", "期待値 0、実測値 980"},
		{"過剰販売", "商品購入", "checkout", oversell, "oversell", "期待値 0、実測値 -1"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			data, err := os.ReadFile("../../examples/" + tc.table + ".names.json")
			if err != nil {
				t.Fatal(err)
			}
			var m goimpl.Mapping
			if err := json.Unmarshal(data, &m); err != nil {
				t.Fatal(err)
			}
			if tc.defect != "" {
				m.Function = tc.defect
			}
			count, err := goimpl.CheckMapped(context.Background(), "../../bin/jpl", "../../examples/"+tc.spec+".jpl", m, tc.fn)
			if tc.wantError != "" {
				if err == nil || !strings.Contains(err.Error(), tc.wantError) {
					t.Fatalf("想定した違反 %q を検出できませんでした: %v", tc.wantError, err)
				}
				t.Log(err)
				return
			}
			if err != nil || count < 8 {
				t.Fatalf("cases=%d err=%v", count, err)
			}
			t.Logf("%d 件一致", count)
		})
	}
}
