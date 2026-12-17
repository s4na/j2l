package goimpl_test

import (
	"encoding/json"
	"testing"

	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/profiles"
)

// Contract terms and pre-call facts come from the test, never the returned value.
func auditCommerce(t *testing.T, name string, row map[string]any, want string) {
	t.Helper()
	plan, err := profiles.Load("std:" + name)
	if err != nil {
		t.Fatal(err)
	}
	data, err := json.Marshal([]map[string]any{row})
	if err != nil {
		t.Fatal(err)
	}
	events, err := framework.Observations(data)
	if err != nil {
		t.Fatal(err)
	}
	report, err := plan.Audit(events, nil, false)
	if err != nil || report.Counts[want] != 1 || report.OK() != (want == framework.Confirmed) {
		t.Fatalf("%s: %v %+v", name, err, report)
	}
}

func TestIndependentSettlementRules(t *testing.T) {
	for _, tc := range []struct {
		charge func(bool, bool, bool) int64
		sell   func(int64, int64, bool) int64
		want   string
	}{
		{renewal, checkout, framework.Confirmed},
		{duplicateCharge, oversell, framework.Violation},
	} {
		auditCommerce(t, "renewal", map[string]any{
			"operation": "再処理", "fee": 980, "paid": true, "alreadyPaid": true, "cancelled": false,
			"charged": tc.charge(true, false, true),
		}, tc.want)
		auditCommerce(t, "checkout", map[string]any{
			"operation": "欠品", "stock": 1, "quantity": 2, "paid": true,
			"remaining": tc.sell(2, 1, true),
		}, tc.want)
	}
}
