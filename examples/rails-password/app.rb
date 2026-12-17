# frozen_string_literal: true

# ruby examples/rails-password/app_test.rb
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
require "tmpdir"
require "fileutils"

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

class AccountsController < ActionController::Base
  class_attribute :model, default: User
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
