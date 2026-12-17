# frozen_string_literal: true

require_relative "app"
require "action_dispatch/testing/integration"
require "json"
require "open3"

J2L = File.expand_path("../../bin/j2l", __dir__)
SPEC = File.join(__dir__, "パスワード認証.j2l")
abort "先に make build を実行してください" unless File.executable?(J2L)

# 比較用に、通常の変更時だけリンクを残す。
class BeforeFix < User
  def change!(value)
    update!(password: value)
  end
end

class Browser < ActionDispatch::Integration::Session
  PASSWORDS = %w[example-password-A example-password-B].freeze
  OPERATIONS = File.read(SPEC).scan(/操作「([^」]+)」/).flatten.freeze

  def initialize
    super(PasswordApp)
    ActionMailer::Base.deliveries.clear
    User.delete_all
    User.create!(password: PASSWORDS.first)
  end

  def password_index
    user = User.sole
    PASSWORDS.index { |value| user.authenticate(value) } or raise "未知のパスワード"
  end

  def state
    get "/"
    raise "画面の取得に失敗" unless response.ok?

    signed_in = request.session[:user_id] == User.sole.id
    visible = response.body.include?("本人だけのメモ")
    get reset_path
    raise "再設定画面の取得に失敗" unless [200, 403].include?(response.status)
    available = response.ok? && response.body.include?("再設定")
    raise "画面と保存状態が不一致" unless available == User.sole.link_digest.present?

    { "パスワード" => password_index,
      "ログイン中" => signed_in ? 1 : 0,
      "メモを表示" => visible ? 1 : 0,
      "リンクが有効" => available ? 1 : 0 }
  end

  def reset_path
    @path || "/reset/invalid"
  end

  def perform(operation)
    case operation
    when "Aでログイン", "Bでログイン"
      post "/login", params: { password: PASSWORDS.fetch(operation == "Aでログイン" ? 0 : 1) }
    when "ログアウト"
      post "/logout"
    when "再設定メールを送る"
      count = ActionMailer::Base.deliveries.size
      post "/issue"
      raise "メール未発行" unless ActionMailer::Base.deliveries.size == count + 1
      @path = URI(ActionMailer::Base.deliveries.last.body.decoded.strip).path
    when "パスワードを変更する"
      post "/change", params: { password: PASSWORDS.fetch(1 - password_index) }
    when "最後のリンクで再設定する"
      post reset_path, params: { password: PASSWORDS.fetch(1 - password_index) }
    else
      raise operation
    end
    raise "予期しない応答 #{response.status}" unless [200, 401, 403].include?(response.status)
  end
end

# 各経路を空の DB と新しい Cookie から再生し、実測した遷移先を登録する。
def collect(model)
  AccountsController.model = model
  states = { "0" => Browser.new.state }
  paths = [[]]
  transitions = []
  paths.each_with_index do |path, index|
    Browser::OPERATIONS.each do |operation|
      browser = Browser.new
      path.each { |step| browser.perform(step) }
      from = index.to_s
      raise "再現できない状態" unless browser.state == states.fetch(from)

      browser.perform(operation)
      observed = browser.state
      to = states.key(observed)
      unless to
        to = states.size.to_s
        states[to] = observed
        paths << path + [operation]
      end
      transitions << { from:, operation:, to:, delta: {} }
    end
  end
  { initial: "0", states:, counters: [], transitions: }
end

table = File.join(ROOT, "rails.json")
[BeforeFix, User].each do |model|
  machine = collect(model)
  File.write(table, JSON.generate(machine))
  out, status = Open3.capture2(J2L, "refine", SPEC, table)
  abort "j2l refine の実行に失敗しました" unless [0, 1].include?(status.exitstatus)
  result = JSON.parse(out)
  if model == BeforeFix
    abort out unless status.exitstatus == 1 && result["status"] == "不一致" && result["field"] == "リンクが有効"
    abort out unless result.values_at("expected", "actual") == [0, 1]
    puts "修正前　不一致　#{result.fetch('steps').join(' → ')}"
  else
    abort out unless status.success? && result["status"] == "条件付きで証明済み"
    abort out unless result.values_at("states", "transitions") == [8, 48]
    puts "修正後　#{result.fetch('status')}（#{machine[:states].size}状態、#{machine[:transitions].size}遷移）"
  end
end

# 同じ「無効」でも、未発行・変更前・使用済みの URL は異なる。実際の URL で再確認する。
[BeforeFix, User].each do |model|
  AccountsController.model = model
  browser = Browser.new
  %w[Aでログイン 再設定メールを送る パスワードを変更する ログアウト].each { |op| browser.perform(op) }
  browser.perform("最後のリンクで再設定する")
  expected = model == BeforeFix ? [200, 0] : [403, 1]
  raise "変更前のリンクの扱いが不正" unless [browser.response.status, browser.password_index] == expected
  browser.perform("再設定メールを送る")
  browser.perform("最後のリンクで再設定する")
  raise "再設定に失敗" unless browser.response.ok?
  current = browser.password_index
  browser.perform("最後のリンクで再設定する")
  raise "リンクを再利用できた" unless browser.response.forbidden? && browser.password_index == current
end
