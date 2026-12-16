require "test_helper"

# Compare the extracted finite machine against independently observed Rails
# requests. Each case starts at the same fixture in its own savepoint.
class JplRefinementTest < ActionDispatch::IntegrationTest
  STATES = %w[open closed postponed].freeze
  ACTIONS = %w[完了する 再開する 保留にする].freeze
  CANCEL = "（取消）"
  COUNTERS = %w[完了履歴 再開履歴 保留履歴 履歴合計].freeze
  PREPARE = {"closed" => "完了する", "postponed" => "保留にする"}.freeze
  TRACES = {"closed" => "close-postpone.json", "postponed" => "double-postpone.json"}.freeze

  test "each extracted transition agrees with HTTP, the card view and stored effects" do
    machine = JSON.parse(File.read(ENV.fetch("JPL_MACHINE")))
    @states = machine.fetch("states")
    assert_equal STATES.sort, @states.keys.sort
    assert_equal "open", machine.fetch("initial")
    assert_equal COUNTERS.sort, machine.fetch("counters").sort

    rows = machine.fetch("transitions")
    expected = STATES.product(ACTIONS + ACTIONS.map { |action| action + CANCEL })
    keys = rows.map { |row| [row.fetch("from"), row.fetch("operation")] }
    assert_equal expected.sort, keys.sort
    transitions = keys.zip(rows).to_h

    sign_in_as :kevin
    @card = cards(:logo)
    assert @card.published?
    original = counters
    checked = 0
    [false, true].each do |past|
      transitions.each do |(from, operation), row|
        @scenario = "from=#{from} operation=#{operation} past=#{past}"
        ActiveRecord::Base.transaction(requires_new: true) do
          initial = assert_state("open")
          assert_equal original, initial.slice(*COUNTERS), @scenario
          prepare(from, past)
          before = assert_state(from)
          action = operation.delete_suffix(CANCEL)
          ActiveRecord::Base.transaction(requires_new: true) do
            perform_action(action)
            if operation.end_with?(CANCEL)
              # Check the writes actually occurred before discarding them.
              assert_effects(transitions.fetch([from, action]), before)
              raise ActiveRecord::Rollback
            end
          end
          after = assert_effects(row, before)
          if !past && operation == "保留にする" && TRACES.key?(from) && ENV["JPL_OBSERVATIONS"]
            record_trace(from, operation, original, initial, before, after)
          end
          checked += 1
          raise ActiveRecord::Rollback
        end
      end
    end
    assert_equal 36, checked
    puts "JPL_REFINEMENT rows=#{checked}"
  end

  private

  def prepare(from, past)
    if past
      before = counters
      perform_action("完了する")
      perform_action("再開する")
      assert_equal({"完了履歴" => 1, "再開履歴" => 1, "保留履歴" => 0, "履歴合計" => 2}, delta(before), @scenario)
      assert_state("open")
    end
    perform_action(PREPARE.fetch(from)) unless from == "open"
  end

  def perform_action(action)
    case action
    when "完了する"
      post card_closure_path(@card), as: :json
    when "再開する"
      delete card_closure_path(@card), as: :json
    when "保留にする"
      post card_not_now_path(@card), as: :json
    else
      flunk @scenario
    end
    assert_response :no_content, @scenario
  end

  def assert_effects(row, before)
    after = assert_state(row.fetch("to"))
    assert_equal row.fetch("delta"), delta(before, after), @scenario
    after
  end

  def record_trace(from, operation, original, initial, before, after)
    # The model counts changes since the start, not the fixture's pre-existing events.
    relative = ->(state) { state.merge(delta(original, state)) }
    steps = [
      {operation: PREPARE.fetch(from), after: relative.call(before)},
      {operation: operation, after: relative.call(after)}
    ]
    path = File.join(ENV.fetch("JPL_OBSERVATIONS"), TRACES.fetch(from))
    File.write(path, JSON.generate(initial: relative.call(initial), steps: steps))
  end

  def assert_state(name)
    get card_path(@card), as: :json
    assert_response :ok, @scenario
    body = response.parsed_body
    assert_equal @card.id, body.fetch("id"), @scenario
    postponed = Card::NotNow.where(card: @card).count
    assert_equal name == "postponed" ? 1 : 0, postponed, @scenario
    shown_postponed = body.fetch("postponed")
    assert_equal name == "postponed", shown_postponed, @scenario
    closed = Closure.where(card: @card).count
    assert_equal name == "closed" ? 1 : 0, closed, @scenario
    shown_closed = body.fetch("closed")
    assert_equal name == "closed", shown_closed, @scenario
    observed = {"完了" => closed, "完了表示" => shown_closed ? 1 : 0,
                "保留" => postponed, "保留表示" => shown_postponed ? 1 : 0}
    assert_equal @states.fetch(name), observed, @scenario
    observed.merge(counters)
  end

  def counters
    events = Event.where(eventable: @card)
    {"完了履歴" => events.where(action: "card_closed").count,
     "再開履歴" => events.where(action: "card_reopened").count,
     "保留履歴" => events.where(action: "card_postponed").count, "履歴合計" => events.count}
  end

  def delta(before, after = counters)
    COUNTERS.to_h { |name| [name, after.fetch(name) - before.fetch(name)] }
  end
end
