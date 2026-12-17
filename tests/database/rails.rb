require "digest"
require "json"

require_relative "connect"

class TestOrder < ActiveRecord::Base
  self.table_name = "jpl_orders"
  self.primary_key = "id"
end

def observe_lookup(id)
  observations = []
  listener = lambda do |event|
    payload = event.payload
    next unless payload[:name] == "TestOrder Pluck" && !payload[:cached]
    binds = payload.fetch(:binds)
    observations << {
      operation: "lookup", sample: "case#{id}", shape: Digest::SHA256.hexdigest(payload.fetch(:sql)),
      bindings: binds.size, bound: binds.any? { |b| b.name == "id" && b.value_for_database == id }
    }
  end
  ActiveSupport::Notifications.subscribed(listener, "sql.active_record") do
    raise "unexpected order" unless yield.pluck(:order_no) == [100 + id]
  end
  raise "expected one query" unless observations.one?
  puts JSON.generate(observations.first)
end

TestOrder.with_connection do |connection|
  File.foreach(File.join(__dir__, "setup.sql")) { |sql| connection.execute(sql) }
  query = File.read(File.join(__dir__, "integrity.sql"))
  snapshot = -> { puts connection.select_value(query) }
  snapshot.call
  [{ order_no: 101 }, { customer_id: 99 }].each do |change|
    TestOrder.transaction do
      TestOrder.find(2).update!(change)
      snapshot.call
      raise ActiveRecord::Rollback
    end
  end

  first = { id: 4, order_no: 104, customer_id: 1 }
  [false, true].each do |partial|
    TestOrder.create!(first) if partial
    TestOrder.transaction do
      TestOrder.create!(first) unless partial
      TestOrder.create!(id: 5, order_no: 105, customer_id: 2)
      raise ActiveRecord::Rollback
    end
    snapshot.call
  end
  observe_lookup(1) { TestOrder.where(id: 1) }
  observe_lookup(2) { TestOrder.where(id: 2) }
  observe_lookup(3) { TestOrder.where("id = 3") }
end
