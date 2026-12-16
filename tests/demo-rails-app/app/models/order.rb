class Order < ActiveRecord::Base
  def self.purchase(key, qty)
    prior = find_by(id: key)
    return prior.qty == qty && !prior.cancelled? ? :ok : :conflict if prior

    changed = Inventory.where(stock: qty..).update_all(["stock = stock - ?", qty])
    return :conflict if changed.zero?

    create!(id: key, qty: qty)
    :created
  end

  def self.cancel(key)
    order = find_by(id: key)
    return :not_found unless order
    return :ok if order.cancelled?

    Inventory.update_all(["stock = stock + ?", order.qty])
    order.update!(cancelled: true)
    :ok
  end
end
