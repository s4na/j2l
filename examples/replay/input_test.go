//go:build quint

package replay

import (
	"os"
	"testing"
)

// Order IDs are opaque. Quotes, percent signs and underscores have no special
// meaning. A similar existing ID must survive both retries and cancellation.
func TestLiteralOrderIDs(t *testing.T) {
	for _, lang := range []string{"go", "rails"} {
		t.Run(lang, func(t *testing.T) {
			a := start(t, os.Getenv("REPLAY_DIR"), lang)
			const first = "O'Brien-2026-A"
			const second = "O'Brien-%-_"
			one := step{Stock: integer{"2"}, Sold: integer{"1"}}
			two := step{Stock: integer{"1"}, Sold: integer{"2"}}
			orders := map[string]bool{first: false}
			a.request("POST", first).check(t, 201, one)
			a.verify(t, one, orders)

			// The client cannot set server-managed fields through the JSON body.
			a.requestWithBody("POST", second, `{"cancelled":true,"stock":0,"id":"other"}`).check(t, 201, two)
			orders[second] = false
			a.verify(t, two, orders)
			a.request("POST", second).check(t, 200, two)
			a.verify(t, two, orders)
			a.request("DELETE", second).check(t, 200, one)
			orders[second] = true
			a.verify(t, one, orders)
			a.request("POST", first).check(t, 200, one)
			a.verify(t, one, orders)
		})
	}
}
