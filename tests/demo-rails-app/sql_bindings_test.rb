require "digest"
require "json"
require "open3"
require "tmpdir"

# Run the real order lookup on a fresh test database. Only send the statement
# fingerprint and binding evidence to j2l, never the SQL text or input values.
def observe_lookup(sample, key)
  observations = []
  listener = lambda do |event|
    payload = event.payload
    next unless payload[:name] == "Order Load" && !payload[:cached]

    binds = payload.fetch(:binds)
    observations << {
      operation: "Railsの注文検索",
      sample: sample,
      shape: Digest::SHA256.hexdigest(payload.fetch(:sql)),
      bindings: binds.size,
      bound: binds.any? { |b| b.name == "id" && b.value_for_database == key }
    }
  end

  ActiveSupport::Notifications.subscribed(listener, "sql.active_record") do
    raise "注文を保存できませんでした" unless Order.purchase(key, 1) == :created
  end
  raise "注文検索を1回だけ記録できるはずです" unless observations.size == 1
  observations.first
end

Dir.mktmpdir do |dir|
  ENV.delete("DATABASE_URL")
  ENV["RAILS_ENV"] = "test"
  ENV["TICKET_DB"] = File.join(dir, "test.sqlite")
  system("bin/rails", "db:migrate", out: File::NULL, exception: true)
  require_relative "config/environment"

  samples = { "first" => "order-a", "second" => "order-b" }
  raise "異なる注文IDが必要です" unless samples.values.uniq.size == 2
  rows = Order.transaction do
    samples.map { |sample, key| observe_lookup(sample, key) }
  end
  output, status = Open3.capture2("../../bin/j2l", "audit", "std:sql", "--events", "-", "--json",
                                 stdin_data: JSON.generate(rows))
  report = JSON.parse(output)
  unless status.success? && report.fetch("checked") == 1 && report.fetch("operations") == 1
    raise "Railsの注文検索でSQLのバインドを確認できませんでした"
  end
end
