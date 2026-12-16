require "test_helper"
require "json"

class JplHttpTest < ActionDispatch::IntegrationTest
  STATES = %w[open closed postponed].freeze
  OPERATIONS = %w[取得する 完了する 再開する 保留にする].freeze
  SENSITIVE = /cookie|auth|token|secret|signature|session|csrf|credential|api-key/i

  test "collect the complete JSON exchange and independent storage effects" do
    @actor = users(:kevin)
    sign_in_as @actor
    @card = cards(:logo)
    assert @card.published?
    bindings = {
      id: @card.id, number: @card.number, actor: @actor.id, cardPath: card_path(@card),
      closurePath: card_closure_path(@card), postponePath: card_not_now_path(@card)
    }
    exchanges = []
    observations = []
    STATES.product(OPERATIONS).each do |state, operation|
      ActiveRecord::Base.transaction(requires_new: true) do
        assert_equal({"完了" => false, "保留" => false}, stored_state)
        observations << capture_operation("完了する") if state == "closed"
        observations << capture_operation("保留にする") if state == "postponed"
        row = capture_operation(operation)
        assert_equal({"完了" => state == "closed", "保留" => state == "postponed"}, row.fetch(:before))
        exchanges << row
        after = row.fetch(:after)
        # Capture the follow-up read separately, preserving the write's own response.
        unless operation == "取得する"
          read = capture_operation("取得する")
          assert_equal after, read.fetch(:before)
          observations << read
        end
        assert_equal 200, response.status
        card = body_of(response.body).fetch(:json)
        assert card.fetch("id") == @card.id
        assert card.fetch("closed") == after.fetch("完了")
        assert card.fetch("postponed") == after.fetch("保留")
        raise ActiveRecord::Rollback
      end
    end
    assert_equal 12, exchanges.size
    assert_equal 17, observations.size
    File.write(ENV.fetch("JPL_HTTP"), JSON.generate(bindings: bindings, exchanges: exchanges, observations: observations))
    puts "JPL_HTTP rows=#{exchanges.size} observations=#{observations.size}"
  end

  private

  def capture_operation(operation)
    before = stored_state
    start = event_counts
    perform_operation(operation)
    after = stored_state
    effects = event_counts.to_h { |key, count| [key, count - start.fetch(key)] }
    {
      operation: operation, before: before, after: after, effects: effects,
      request: {
        actor: @actor.id, method: request.request_method, path: request.path,
        query: request.query_parameters, headers: request_headers, body: body_of(request.raw_post)
      },
      response: {status: response.status, headers: response_headers, body: body_of(response.body)}
    }
  end

  def perform_operation(name)
    case name
    when "取得する" then get card_path(@card), as: :json
    when "完了する" then post card_closure_path(@card), as: :json
    when "再開する" then delete card_closure_path(@card), as: :json
    when "保留にする" then post card_not_now_path(@card), as: :json
    else flunk "unknown operation"
    end
    assert_equal(name == "取得する" ? 200 : 204, response.status)
  end

  def stored_state
    ActiveRecord::Base.uncached do
      {"完了" => Closure, "保留" => Card::NotNow}.transform_values do |model|
        count = model.where(card_id: @card.id).count
        assert_includes [0, 1], count
        count == 1
      end
    end
  end

  def event_counts
    Event.uncached do
      events = Event.where(eventable: @card)
      {"完了履歴" => events.where(action: "card_closed").count,
       "再開履歴" => events.where(action: "card_reopened").count,
       "保留履歴" => events.where(action: "card_postponed").count, "履歴合計" => events.count}
    end
  end

  def body_of(raw)
    return {} if raw.nil? || raw.empty?
    {json: JSON.parse(raw, allow_duplicate_key: false)}
  rescue JSON::ParserError
    flunk "invalid or duplicate JSON member"
  end

  def request_headers
    request.env.each_with_object({}) do |(key, value), result|
      next unless key.start_with?("HTTP_") || %w[CONTENT_TYPE CONTENT_LENGTH].include?(key)
      add_header(result, key.delete_prefix("HTTP_").tr("_", "-"), value)
    end
  end

  def response_headers
    response.headers.each_with_object({}) do |(key, value), result|
      add_header(result, key, value)
    end
  end

  def add_header(result, key, value)
    name = key.downcase
    flunk "duplicate HTTP header" if result.key?(name)
    result[name] = SENSITIVE.match?(name) ? "[REDACTED]" : Array(value).join(", ")
  end
end
