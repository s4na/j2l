# Loaded by the upstream Rails test runner, outside its application tree.
require "test_helper"
require "open3"
require "tempfile"

class J2lContractsTest < ActionDispatch::IntegrationTest
  test "board membership changes appear in the reader's JSON index" do
    board = boards(:private)
    reader = users(:david)
    owner = users(:kevin)
    observations = []
    admin = open_session
    admin.integration_session.default_url_options = integration_session.default_url_options.dup
    admin.sign_in_as owner
    sign_in_as reader

    [false, true, false].each_with_index do |shared, step|
      if step.positive?
        admin.patch admin.board_path(board), as: :json, params: {
          board: { all_access: false }, user_ids: shared ? [owner.id, reader.id] : [owner.id]
        }
        admin.assert_response :ok
      end
      assert_equal shared, Access.exists?(board: board, user: reader)

      get boards_path, as: :json
      assert_response :ok
      ids = response.parsed_body.map { |row| row.fetch("id") }
      assert_equal ids.uniq, ids
      candidates = %i[writebook private miltons_wish_list].to_h { |name| [name, boards(name).id] }
      assert_empty ids - candidates.values

      # Derive the expected permission from the scenario, never from the response or DB.
      grants = [{ 利用者: "reader", 範囲: "writebook", 役割: "member" }]
      grants << { 利用者: "reader", 範囲: "private", 役割: "member" } if shared
      candidates.each do |name, id|
        observations << {
          operation: "一覧", user: "reader", scopes: [name.to_s], roles: ["member"],
          grants: grants, allowed: ids.include?(id)
        }
      end
    end
    audit("roles", observations, 9)
    # Only alter a local observation to check that a stale listing fails the rule.
    stale = observations.dup
    index = observations.rindex { |row| row[:scopes] == ["private"] }
    stale[index] = stale.fetch(index).merge(allowed: true)
    reject("roles", stale, "権限.役割による判定", index + 1)
  end

  test "every model transition agrees with the card API and stored effects" do
    sign_in_as :kevin
    card = cards(:logo)
    traces = JSON.parse(File.read(ENV.fetch("J2L_TRACES")))
    states = traces.to_h { |t| [t.fetch("steps"), Integer(t.fetch("state").fetch(0))] }
    actions = %w[完了する 再開する]
    assert_equal [[], [actions.first]].product(actions).map(&:flatten).sort, states.keys.sort

    expected = snapshot(card)
    assert_equal 0, expected.fetch(:closed)
    history = []
    states.each_key do |steps|
      # Reopen at the end of each path to start the next path at the model's initial state.
      assert_equal 0, expected.fetch(:closed)
      (steps + [actions.last]).each_with_index do |action, index|
        target = states.fetch(index == steps.size ? [action] : steps.take(index + 1))
        before = snapshot(card)
        if action == actions.first
          post card_closure_path(card), as: :json
        else
          delete card_closure_path(card), as: :json
        end
        assert_response :no_content
        if target != expected.fetch(:closed)
          expected = expected.dup
          expected[:closed] = target
          expected[target == 1 ? :completions : :reopenings] += 1
          expected[:events] += 1
        end
        history << {
          operation: action, stream: "card", step: history.length + 1, success: true,
          before: before, expected: expected, after: snapshot(card)
        }
        get card_path(card), as: :json
        assert_response :ok
        assert_equal target == 1, response.parsed_body.fetch("closed")
      end
    end
    audit("history", history, 2 * history.size - 1)
    # The two states are valid in isolation. Their order must still be checked.
    broken = history.dup
    broken[-1] = broken.last.merge(before: broken.last.fetch(:before).merge(events: -1))
    reject("history", broken, "DB.更新の連続性")
  end

  test "rolling back a card change restores its state and event log" do
    sign_in_as :kevin
    card = cards(:logo)
    before = snapshot(card)
    assert_equal 0, before.fetch(:closed)
    expected = before.merge(closed: 1, completions: before.fetch(:completions) + 1,
      events: before.fetch(:events) + 1)

    ActiveRecord::Base.transaction(requires_new: true) do
      post card_closure_path(card), as: :json
      assert_response :no_content
      assert_equal expected, snapshot(card)
      raise ActiveRecord::Rollback
    end

    row = { operation: "完了する", success: false, before: before, expected: expected, after: snapshot(card) }
    audit("atomicity", [row], 1)
    get card_path(card), as: :json
    assert_response :ok
    assert_equal false, response.parsed_body.fetch("closed")
    leftover = row.fetch(:after).merge(events: expected.fetch(:events))
    reject("atomicity", [row.merge(after: leftover)], "DB.一括更新")
  end

  private

  def snapshot(card)
    events = Event.where(eventable: card)
    {
      closed: Closure.where(card: card).count, events: events.count,
      completions: events.where(action: "card_closed").count,
      reopenings: events.where(action: "card_reopened").count
    }
  end

  def report(profile, rows, exit_code)
    Tempfile.create("observations") do |file|
      file.write(JSON.generate(rows))
      file.flush
      out, err, status = Open3.capture3(ENV.fetch("J2L_BIN"), "audit", "std:#{profile}",
        "--events", file.path, "--json")
      assert_equal exit_code, status.exitstatus, "#{err}\n#{out}"
      JSON.parse(out)
    end
  end

  def audit(profile, rows, checks)
    assert_equal({ "実行確認" => checks }, report(profile, rows, 0).fetch("counts"))
  end

  def reject(profile, rows, property, row = rows.size)
    failures = report(profile, rows, 1).fetch("results").reject { |r| r.fetch("status") == "実行確認" }
    assert_equal [[property, "違反", row]], failures.map { |r| r.values_at("property", "status", "row") }
  end
end
