package goimpl

import (
	"context"
	"encoding/json"
	"go/token"
	"os"
	"reflect"
	"slices"
	"testing"
)

func payment(amount int64, member bool) int64 {
	if member && amount >= 10000 {
		return amount - 1000
	}
	return amount
}

func paymentNames(t *testing.T) Mapping {
	t.Helper()
	data, err := os.ReadFile("../../examples/payment.names.json")
	if err != nil {
		t.Fatal(err)
	}
	var m Mapping
	if err = json.Unmarshal(data, &m); err != nil {
		t.Fatal(err)
	}
	return m
}

func TestCheckMapped(t *testing.T) {
	n, err := CheckMapped(context.Background(), "../../bin/jpl", "../../examples/会員割引.jpl", paymentNames(t), payment)
	if err != nil || n < 6 {
		t.Fatalf("cases=%d err=%v", n, err)
	}
}

func TestParameterOrder(t *testing.T) {
	var s suite
	if err := json.Unmarshal([]byte(`{"inputs":[{"name":"会員"},{"name":"購入金額"}]}`), &s); err != nil {
		t.Fatal(err)
	}
	d, err := declaration(token.NewFileSet(), reflect.ValueOf(payment))
	if err != nil {
		t.Fatal(err)
	}
	order, err := paymentNames(t).order(d, s)
	if err != nil || !slices.Equal(order, []int{1, 0}) {
		t.Fatalf("order=%v err=%v", order, err)
	}
	for _, change := range []func(*Mapping){
		func(m *Mapping) { m.Function = "other" },
		func(m *Mapping) { m.Inputs = m.Inputs[:1] },
		func(m *Mapping) { m.Inputs[1].Input = "会員" },
		func(m *Mapping) { m.Inputs[1].Parameter = "member" },
		func(m *Mapping) { m.Inputs[1].Parameter = "price" },
		func(m *Mapping) { m.Inputs[1].Input = "価格" },
	} {
		m := paymentNames(t)
		change(&m)
		if _, err := m.order(d, s); err == nil {
			t.Fatalf("accepted %+v", m)
		}
	}
}
