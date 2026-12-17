require "json"
require "open3"
require "tmpdir"

# This controller is only dispatched in-process. No routes are added to the app.
Dir.mktmpdir do |dir|
  if ARGV == ["--database"]
    require_relative "../database/connect"
    ActiveRecord::Base.lease_connection.create_table(:posts, temporary: true) do |t|
      t.string :author, :body, :memo, null: false
      t.string :visibility, null: false, default: "private"
      t.boolean :trashed, null: false, default: false
    end
  else
    ENV.delete("DATABASE_URL")
    ENV["RAILS_ENV"] = "test"
    ENV["TICKET_DB"] = File.join(dir, "records.sqlite")
    system("bin/rails", "db:migrate", out: File::NULL, exception: true)
    require_relative "config/environment"
  end
  require "rack/mock"

  class Post < ActiveRecord::Base
    validates :body, presence: true
  end

  class RecordsController < ActionController::API
    def update
      post = Post.find(params[:id])
      input = params.require(:post)
      permitted = variant == :permit_all ? input.permit! : input.permit(:body)
      saved = case variant
      when :extra_write
        post.update(permitted.to_h.merge(memo: "changed"))
      when :skip_validation
        post.update_column(:body, permitted.fetch(:body))
      else
        post.update(permitted)
      end
      request.env.fetch("j2l.update").merge!(permittedFields: permitted.keys, saved: saved)
      head(saved || variant == :ignore_failure ? 204 : 422)
    end

    def index
      scope = variant == :missing_scope ? Post.all : Post.where(author: "reader")
      posts = variant == :per_row ? scope.pluck(:id).map { |id| Post.find(id) } : scope.to_a
      render json: posts.map { |post| variant == :all_fields ? post.as_json : post.as_json(only: [:id, :body]) }
    end

    private

    def variant
      request.env.fetch("j2l.variant")
    end
  end

  def observe_update(post, variant)
    before = post.attributes
    observation = { operation: "更新", allowedFields: ["body"] }
    body = [:invalid, :skip_validation, :ignore_failure].include?(variant) ? "" : "edited"
    # The protected author has the same value, so permit! cannot be detected from a DB diff alone.
    payload = { id: post.id, post: { body: body, author: "reader" } }
    response = Rack::MockRequest.new(RecordsController.action(:update)).patch(
      "/posts", input: JSON.generate(payload), "CONTENT_TYPE" => "application/json",
      "j2l.variant" => variant, "j2l.update" => observation
    )
    expected_status = variant == :invalid ? 422 : 204
    raise "#{variant}: unexpected status #{response.status}" unless response.status == expected_status
    after = post.reload.attributes
    rejected = [:invalid, :ignore_failure].include?(variant)
    raise "#{variant}: unexpected stored body" unless post.body == (rejected ? before.fetch("body") : body)
    observation.merge(
      changedFields: before.keys.select { |key| before[key] != after[key] },
      validAfter: post.valid?, successResponse: response.status == 204
    )
  end

  def observe_index(allowed_ids, variant)
    queries = 0
    count = lambda do |event|
      payload = event.payload
      queries += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name])
    end
    response = Post.uncached do
      ActiveSupport::Notifications.subscribed(count, "sql.active_record") do
        Rack::MockRequest.new(RecordsController.action(:index)).get("/posts", "j2l.variant" => variant)
      end
    end
    raise "unexpected status #{response.status}" unless response.status == 200
    posts = JSON.parse(response.body)
    {
      operation: "一覧", allowedIds: allowed_ids, returnedIds: posts.map { |p| p.fetch("id").to_s },
      allowedFields: %w[id body], fields: posts.flat_map(&:keys).uniq, queries: queries, maxQueries: 1
    }
  end

  def check_records(variant, expected)
    Post.transaction do
      owned = Array.new(3) { Post.create!(author: "reader", body: "post", memo: "private") }
      Post.create!(author: "other", body: "other", memo: "private")
      allowed_ids = owned.map { |post| post.id.to_s }
      update = observe_update(owned.first, variant)
      index = observe_index(allowed_ids, variant)
      raise "unexpected query count" unless index[:queries] == (variant == :per_row ? 4 : 1)
      raise "missing posts" unless (allowed_ids - index[:returnedIds]).empty?

      output, status = Open3.capture2("../../bin/j2l", "audit", "std:rails", "--events", "-", "--json",
                                     stdin_data: JSON.generate([update, index]))
      report = JSON.parse(output)
      failures = report.fetch("results").reject { |r| r.fetch("status") == "実行確認" }
      actual = failures.map { |r| [r.fetch("status"), r.fetch("property")] }
      unless status.exitstatus == (expected ? 1 : 0) && actual == (expected ? [["違反", expected]] : [])
        raise "#{variant}: #{report}"
      end
      puts "std:rails #{variant} #{expected ? "違反 #{expected}" : "実行確認"} SQL=#{index[:queries]}"
      raise ActiveRecord::Rollback
    end
  end

  check_records(:normal, nil)
  check_records(:invalid, nil)
  check_records(:permit_all, "Rails.更新項目")
  check_records(:extra_write, "Rails.更新項目")
  check_records(:ignore_failure, "Rails.保存結果")
  check_records(:skip_validation, "Rails.保存結果")
  check_records(:missing_scope, "Rails.一覧の公開範囲")
  check_records(:all_fields, "Rails.一覧の公開範囲")
  check_records(:per_row, "Rails.一覧のSQL回数")
end
