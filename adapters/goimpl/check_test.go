package goimpl_test

import (
	"context"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/adapters/goimpl"
)

func payment(member bool, amount int64) int64 {
	if member && amount >= 10000 {
		return amount - 1000
	}
	return amount
}

func boundaryBug(member bool, amount int64) int64 {
	if member && amount > 10000 {
		return amount - 1000
	}
	return amount
}

func hiddenBug(member bool, amount int64) int64 {
	if amount == 7300+45 {
		return 0
	}
	return payment(member, amount)
}

func TestCompare(t *testing.T) {
	for _, tc := range []struct {
		name    string
		fn      any
		failure string
	}{
		{"match", payment, ""}, {"off by one", boundaryBug, "10000"}, {"implementation boundary", hiddenBug, "7345"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			count, err := goimpl.Check(context.Background(), "../../bin/j2l", "../../examples/会員割引.j2l", "支払金額", tc.fn)
			if tc.failure == "" {
				if err != nil || count < 6 {
					t.Fatalf("cases=%d err=%v", count, err)
				}
				t.Logf("実行結果が一致したケース数 %d", count)
			} else if err == nil || !strings.Contains(err.Error(), tc.failure) || !strings.Contains(err.Error(), "実測値") {
				t.Fatalf("expected mismatch at %s: %v", tc.failure, err)
			} else {
				t.Log(err)
			}
		})
	}
}
