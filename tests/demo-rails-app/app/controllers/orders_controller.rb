class OrdersController < ActionController::API
  def process_order
    key = request.headers["Idempotency-Key"]
    return head :bad_request unless request.get? || key.to_s.bytesize.between?(1, 128)

    qty = Integer(params[:qty], exception: false)
    if request.post? && (request.media_type != "application/json" || !(1..4).cover?(qty))
      return head :bad_request
    end

    status, snapshot = Order.transaction do
      result = if request.post?
        Order.purchase(key, qty)
      elsif request.delete?
        Order.cancel(key)
      else
        :ok
      end
      [result, { stock: Inventory.find(1).stock, orders: Order.where(cancelled: false).order("rowid").pluck(:qty) }]
    end
    render json: snapshot, status: status
  rescue ActiveRecord::StatementInvalid
    head :internal_server_error
  end
end
