//go:build quint

package replay

import (
	"fmt"
	"os"
	"testing"

	"github.com/s4na/japanese2lean/framework"
)

// A retry is a read of the original result. Count committed insertions in
// SQLite independently of the response and compare all persisted fields.
func TestRetryProfiles(t *testing.T) {
	for _, lang := range []string{"go", "rails"} {
		t.Run(lang, func(t *testing.T) {
			a := start(t, os.Getenv("REPLAY_DIR"), lang)
			_, err := a.db.Exec(`CREATE TABLE inserted (key TEXT NOT NULL);
   CREATE TRIGGER count_inserts AFTER INSERT ON orders BEGIN
     INSERT INTO inserted (key) VALUES (NEW.id);
   END`)
			if err != nil {
				t.Fatal(err)
			}
			const id = "one"
			one := step{Stock: integer{"2"}, Sold: integer{"1"}}
			orders := map[string]bool{id: false}
			a.request("POST", id).check(t, 201, one)
			before := a.verify(t, one, orders)
			a.requestWithBody("POST", id, `{"cancelled":true,"stock":0,"id":"two"}`).check(t, 200, one)
			after := a.verify(t, one, orders)
			var count int
			if err := a.db.QueryRow("SELECT count(*) FROM inserted WHERE key=?", id).Scan(&count); err != nil {
				t.Fatal(err)
			}
			auditProfile(t, "std:retry", []framework.Observation{{
				"operation": "再送", "first": before.stock, "retry": after.stock, "commits": count,
			}}, 1)
			auditProfile(t, "std:write", []framework.Observation{{
				"operation": "再送", "before": before.fields(), "after": after.fields(), "allowedFields": []any{},
			}}, 1)
		})
	}
}

func (s snapshot) fields() map[string]any {
	values := s.values()
	for key, v := range values {
		values[key] = fmt.Sprint(v)
	}
	return values
}
