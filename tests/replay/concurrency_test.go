//go:build quint

package replay

import (
	"net/http"
	"testing"

	"github.com/s4na/japanese2lean/framework"
	"github.com/s4na/japanese2lean/profiles"
)

// Each snapshot comes from SQLite, independently of the HTTP response and model.
type snapshot struct {
	stock, sold int
	cancelled   map[string]bool
}

func (s snapshot) inventory() framework.Observation {
	return framework.Observation{
		"operation": "注文の保存状態",
		"inventory": map[string]any{"stock": s.stock},
		"orders":    map[string]any{"sold": s.sold},
	}
}

// Include individual order states so unchanged totals cannot conceal a partial write.
func (s snapshot) values() map[string]any {
	values := map[string]any{"stock": s.stock, "sold": s.sold}
	for id, cancelled := range s.cancelled {
		values["order/"+id] = 1
		if cancelled {
			values["order/"+id] = 0
		}
	}
	return values
}

func (s snapshot) transaction(after snapshot, result response, cancel bool) framework.Observation {
	delta, operation := 1, "購入"
	if cancel {
		delta, operation = -1, "取消"
	}
	expected := s.values()
	expected["stock"] = s.stock - delta
	expected["sold"] = s.sold + delta
	expected["order/"+result.id] = 1
	if cancel {
		expected["order/"+result.id] = 0
	}
	return framework.Observation{
		"operation": operation,
		"success":   result.status >= 200 && result.status < 300,
		"before":    s.values(),
		"after":     after.values(),
		"expected":  expected,
	}
}

func (s snapshot) additions(after snapshot, responses []response) framework.Observation {
	attempts, accepted, committed := []any{}, []any{}, []any{}
	for _, r := range responses {
		attempts = append(attempts, r.id)
		// HTTP 200 replays an existing result. Only 201 claims a new order.
		if r.status == http.StatusCreated {
			accepted = append(accepted, r.id)
		}
	}
	for id := range after.cancelled {
		if _, exists := s.cancelled[id]; !exists {
			committed = append(committed, id)
		}
	}
	return framework.Observation{
		"operation": "同時購入",
		"attempts":  attempts,
		"accepted":  accepted,
		"committed": committed,
		"before":    s.sold,
		"after":     after.sold,
	}
}

func auditProfile(t *testing.T, name string, rows []framework.Observation, count int) {
	t.Helper()
	plan, err := profiles.Load(name)
	if err != nil {
		t.Fatal(err)
	}
	report, err := plan.Audit(rows, nil, false)
	if err != nil || !report.OK() || report.Counts[framework.Confirmed] != count {
		t.Fatalf("%s: %v %+v", name, err, report)
	}
}
