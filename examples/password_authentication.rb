# frozen_string_literal: true

# make build && ruby examples/password_authentication.rb
ENV["RAILS_ENV"] = "test"
ENV["DATABASE_URL"] = "sqlite3::memory:"
require "bundler/inline"

gemfile do
  source "https://rubygems.org"
  gem "rails", "8.1.4.1"
  gem "sqlite3", "2.10.2"
  gem "bcrypt", "3.1.22"
end

require "rails"
require "active_record/railtie"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_dispatch/testing/integration"
require "tmpdir"
require "fileutils"
require "json"
require "open3"

J2L = File.expand_path("../bin/j2l", __dir__)
abort "先に make build を実行してください" unless File.executable?(J2L)
ROOT = Dir.mktmpdir("j2l-password")
at_exit { FileUtils.remove_entry(ROOT) }

class PasswordApp < Rails::Application
  config.root = ROOT
  config.eager_load = false
  config.secret_key_base = SecureRandom.hex(64)
  config.logger = Logger.new(nil)
  config.hosts << "www.example.com"
  config.action_mailer.delivery_method = :test
  config.action_dispatch.show_exceptions = :none
end

PasswordApp.initialize!
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table :users do |t|
    t.string :password_digest, null: false
    t.string :link_digest
  end
end

class User < ActiveRecord::Base
  has_secure_password reset_token: false

  def issue!
    token = SecureRandom.urlsafe_base64
    update!(link_digest: Digest::SHA256.hexdigest(token))
    ActionMailer::Base.mail(
      from: "app@example.com", to: "user@example.com", subject: "パスワード再設定",
      body: "https://www.example.com/reset/#{token}"
    ).deliver_now
  end

  def change!(value)
    update!(password: value, link_digest: nil)
  end

  def valid_link?(token)
    link_digest == Digest::SHA256.hexdigest(token)
  end

  def redeem!(token, value)
    return false unless valid_link?(token)

    update!(password: value, link_digest: nil)
  end
end

# 比較用に、通常の変更時だけリンクを残す。
class BeforeFix < User
  def change!(value)
    update!(password: value)
  end
end

class AccountsController < ActionController::Base
  class_attribute :model
  before_action { @user = model.sole }

  def show
    render inline: <<~ERB
      <% if session[:user_id] == @user.id %>
        <h1>マイページ</h1>
        <p>本人だけのメモ</p>
      <% else %>
        <h1>ログイン</h1>
        <%= form_with url: "/login" do |f| %>
          <%= f.password_field :password %>
          <%= f.submit "ログイン" %>
        <% end %>
      <% end %>
    ERB
  end

  def login
    reset_session
    session[:user_id] = @user.id if @user.authenticate(params.require(:password))
    head(session[:user_id] ? :ok : :unauthorized)
  end

  def logout
    reset_session
    head :ok
  end

  def issue
    @user.issue!
    head :ok
  end

  def change
    return head :unauthorized unless session[:user_id] == @user.id

    @user.change!(params.require(:password))
    head :ok
  end

  def edit
    return head :forbidden unless @user.valid_link?(params.require(:token))

    render inline: <<~ERB
      <%= form_with url: request.path do |f| %>
        <%= f.password_field :password %>
        <%= f.submit "再設定" %>
      <% end %>
    ERB
  end

  def reset
    changed = @user.redeem!(params.require(:token), params.require(:password))
    head(changed ? :ok : :forbidden)
  end
end

PasswordApp.routes.draw do
  root "accounts#show"
  post "/login", to: "accounts#login"
  post "/logout", to: "accounts#logout"
  post "/issue", to: "accounts#issue"
  post "/change", to: "accounts#change"
  get "/reset/:token", to: "accounts#edit"
  post "/reset/:token", to: "accounts#reset"
end

SPEC = <<~J2L
  システム「パスワード認証」
    # パスワードは A が 0、B が 1。ほかの項目は 1 が「はい」。
    初期 パスワード = 0
    初期 ログイン中 = 0
    初期 メモを表示 = 0
    初期 リンクが有効 = 0
    不変 パスワード は 0以上 かつ パスワード は 1以下
    不変 ログイン中 は 0以上 かつ ログイン中 は 1以下
    不変 リンクが有効 は 0以上 かつ リンクが有効 は 1以下
    不変 メモを表示 = ログイン中

    操作「Aでログイン」
      更新 ログイン中 = 1 - パスワード
      更新 メモを表示 = 1 - パスワード

    操作「Bでログイン」
      更新 ログイン中 = パスワード
      更新 メモを表示 = パスワード

    操作「ログアウト」
      更新 ログイン中 = 0
      更新 メモを表示 = 0

    操作「再設定メールを送る」
      更新 リンクが有効 = 1

    操作「パスワードを変更する」
      更新 パスワード = もし ログイン中 = 1 なら 1 - パスワード それ以外 パスワード
      更新 リンクが有効 = もし ログイン中 = 1 なら 0 それ以外 リンクが有効

    操作「最後のリンクで再設定する」
      更新 パスワード = もし リンクが有効 = 1 なら 1 - パスワード それ以外 パスワード
      更新 リンクが有効 = 0
J2L

class Browser < ActionDispatch::Integration::Session
  PASSWORDS = %w[example-password-A example-password-B].freeze
  OPERATIONS = SPEC.scan(/操作「([^」]+)」/).flatten.freeze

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

spec = File.join(ROOT, "password.j2l")
table = File.join(ROOT, "rails.json")
File.write(spec, SPEC)
[BeforeFix, User].each do |model|
  machine = collect(model)
  File.write(table, JSON.generate(machine))
  out, status = Open3.capture2(J2L, "refine", spec, table)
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
