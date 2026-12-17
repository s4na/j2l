package shop

func checkout(quantity, stock int64, paid bool) int64 {
	if !paid || quantity <= 0 || quantity > stock {
		return stock
	}
	return stock - quantity
}
