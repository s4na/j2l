# Each run observes the same scenarios. Only the parent process knows which
# implementation was loaded. Expectations live in the Japanese models.
require "test_helper"

class JplProbesTest < ActionDispatch::IntegrationTest
  test "contents" do
    sign_in_as :kevin
    draft = boards(:writebook).cards.create!(creator: users(:kevin), status: :drafted)
    state = lambda do
      draft.reload
      { タイトルあり: bit(draft.title.present?), 本文あり: bit(draft.description.present?),
        入力済み: bit(draft.filled?) }
    end

    observe("contents", state.call) do |record|
      [["タイトルを入力", {title: "A"}], ["本文を入力", {description: "B"}],
       ["タイトルを消す", {title: ""}], ["本文を消す", {description: ""}]].each do |op, update|
        draft.update!(update)
        record.call(op, state.call)
      end
    end
  end

  test "edit" do
    board = boards(:writebook)
    edit = lambda do |actor, target, name|
      session = signed_session(actor)
      session.patch session.board_path(target), params: {board: {name: name}}, as: :json
      status = session.response.status
      assert_includes [200, 403], status
      { 管理者: bit(actor.role == "admin"), 作成者: bit(target.creator_id == actor.id),
        更新成功: bit(status == 200), 変更を保存: bit(target.reload.name == name) }
    end

    observe("edit", edit.call(users(:jz), board, "Initial")) do |record|
      record.call("作成者以外の管理者が変更", edit.call(users(:kevin), board, "A"))
      record.call("管理者以外の作成者が変更", edit.call(users(:david), board, "B"))
      record.call("管理者でもある作成者が変更", edit.call(users(:kevin), boards(:private), "C"))
      record.call("管理者でも作成者でもない人が変更", edit.call(users(:jz), board, "D"))
    end
  end

  test "sharing" do
    board = boards(:private)
    owner, reader = users(:kevin, :david)
    admin = signed_session(owner)
    sign_in_as reader
    state = lambda do |shared|
      get boards_path, as: :json
      assert_response :ok
      ids = response.parsed_body.map { |b| b.fetch("id") }
      { 共有中: bit(shared), 閲覧権限: bit(Access.exists?(board: board, user: reader)),
        一覧に表示: bit(ids.include?(board.id)) }
    end

    observe("sharing", state.call(false)) do |record|
      [true, true, false, false].each do |shared|
        admin.patch admin.board_path(board), as: :json, params: {
          board: {all_access: false}, user_ids: shared ? [owner.id, reader.id] : [owner.id]
        }
        admin.assert_response :ok
        record.call(shared ? "共有する" : "共有を解除する", state.call(shared))
      end
    end
  end

  test "history" do
    sign_in_as :kevin
    card = cards(:logo)
    events = Event.where(eventable: card)
    counts = lambda do
      { 完了履歴: events.where(action: "card_closed").count,
        再開履歴: events.where(action: "card_reopened").count, 履歴合計: events.count }
    end
    baseline = counts.call
    state = lambda do
      get card_path(card), as: :json
      assert_response :ok
      current = counts.call
      deltas = baseline.to_h { |key, start| [key, current.fetch(key) - start] }
      deltas.merge(完了: Closure.where(card: card).count, 完了表示: bit(response.parsed_body.fetch("closed")))
    end

    observe("history", state.call) do |record|
      %w[完了する 完了する 再開する（取消） 再開する 再開する 完了する（取消）].each do |op|
        ActiveRecord::Base.transaction(requires_new: true) do
          if op.start_with?("完了")
            post card_closure_path(card), as: :json
          else
            delete card_closure_path(card), as: :json
          end
          assert_response :no_content
          raise ActiveRecord::Rollback if op.end_with?("（取消）")
        end
        record.call(op, state.call)
      end
    end
  end

  private

  def signed_session(user)
    session = open_session
    session.integration_session.default_url_options = integration_session.default_url_options.dup
    session.sign_in_as user
    session
  end

  def bit(value)
    assert_includes [true, false], value
    value ? 1 : 0
  end

  def observe(name, initial)
    steps = []
    yield ->(operation, after) { steps << {operation: operation, after: after} }
    File.write(File.join(ENV.fetch("JPL_OBSERVATIONS"), "#{name}.json"), JSON.generate(initial: initial, steps: steps))
  end
end
