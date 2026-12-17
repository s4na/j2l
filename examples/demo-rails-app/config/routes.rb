Rails.application.routes.draw do
  match "/api/orders", to: "orders#process_order", via: [:get, :post, :delete]
end
