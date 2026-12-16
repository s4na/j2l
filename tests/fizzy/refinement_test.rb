require "test_helper"

# Compare the extracted finite machine against independently observed Rails
# requests. Each case starts at the same fixture in its own savepoint.
class JplRefinementTest < ActionDispatch::IntegrationTest
  STATES = %w[open closed postponed].freeze
  ACTIONS = %w[完了する 再開する].freeze
  CANCEL = "（取消）"
  COUNTERS = %w[完了履歴 再開履歴 履歴合計].freeze

  test "each extracted transition agrees with HTTP, the card view and stored effects" do
    machine = JSON.parse(File.read(ENV.fetch("JPL_MACHINE")))
    @states = machine.fetch("states")
    assert_equal STATES.sort, @states.keys.sort
    assert_equal "postponed", machine.fetch("initial")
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
          assert_equal original, counters, @scenario
          assert_state("open")
          prepare(from, past)
          assert_state(from)
          before = counters
          action = operation.delete_suffix(CANCEL)
          ActiveRecord::Base.transaction(requires_new: true) do
            perform_action(action)
            if operation.end_with?(CANCEL)
              # Check the writes actually occurred before discarding them.
              assert_effects(transitions.fetch([from, action]), before)
              raise ActiveRecord::Rollback
            end
          end
          assert_effects(row, before)
          checked += 1
          raise ActiveRecord::Rollback
        end
      end
    end
    assert_equal 24, checked
    puts "JPL_REFINEMENT rows=#{checked}"
  end

  private

  def prepare(from, past)
    if past
      before = counters
      ACTIONS.each { |action| perform_action(action) }
      assert_equal({"完了履歴" => 1, "再開履歴" => 1, "履歴合計" => 2}, delta(before), @scenario)
      assert_state("open")
    end
    case from
    when "closed"
      perform_action("完了する")
    when "postponed"
      post card_not_now_path(@card), as: :json
      assert_response :no_content, @scenario
    end
  end

  def perform_action(action)
    case action
    when "完了する"
      post card_closure_path(@card), as: :json
    when "再開する"
      delete card_closure_path(@card), as: :json
    else
      flunk @scenario
    end
    assert_response :no_content, @scenario
  end

  def assert_effects(row, before)
    assert_state(row.fetch("to"))
    assert_equal row.fetch("delta"), delta(before), @scenario
  end

  def assert_state(name)
    get card_path(@card), as: :json
    assert_response :ok, @scenario
    body = response.parsed_body
    assert_equal @card.id, body.fetch("id"), @scenario
    postponed = Card::NotNow.where(card: @card).count
    assert_equal name == "postponed" ? 1 : 0, postponed, @scenario
    assert_equal name == "postponed", body.fetch("postponed"), @scenario
    closed = Closure.where(card: @card).count
    assert_equal name == "closed" ? 1 : 0, closed, @scenario
    shown = body.fetch("closed")
    assert_equal name == "closed", shown, @scenario
    assert_equal @states.fetch(name), {"完了" => closed, "完了表示" => shown ? 1 : 0}, @scenario
  end

  def counters
    events = Event.where(eventable: @card)
    {"完了履歴" => events.where(action: "card_closed").count,
     "再開履歴" => events.where(action: "card_reopened").count, "履歴合計" => events.count}
  end

  def delta(before)
    counters.to_h { |name, value| [name, value - before.fetch(name)] }
  end
end
