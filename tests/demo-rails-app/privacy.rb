# Offline exercise of Active Record scopes and JSON serialization.
require File.expand_path("config/environment", Dir.pwd)

class Post < ActiveRecord::Base
  def self.visible_to(reader, member)
    audiences = ["public"]
    audiences << "team" if reader == "peer" && member
    where(author: reader).or(where(trashed: false, visibility: audiences))
  end

  def for_reader(reader)
    fields = [:body]
    fields << :memo if author == reader
    as_json(only: fields)
  end
end

def replay(events, content)
  post = Post.create!(author: "owner", body: content.fetch("body"), memo: content.fetch("memo"))
  member = true
  events.each do |event|
    case event
    when "一般公開" then post.update!(visibility: "public")
    when "チームに共有" then post.update!(visibility: "team")
    when "本人だけに戻す" then post.update!(visibility: "private")
    when "ごみ箱に移す" then post.update!(trashed: true)
    when "復元" then post.update!(trashed: false, visibility: "private")
    when "共有相手がチームを抜ける" then member = false
    when "共有相手がチームに戻る" then member = true
    else raise event
    end
  end

  %w[owner peer other guest].to_h do |reader|
    scope = Post.visible_to(reader, member)
    list = scope.map { |row| row.for_reader(reader) }
    detail = scope.find_by(id: post.id)&.for_reader(reader)
    [reader, { list: list, detail: detail }]
  end
end

input = JSON.parse($stdin.read)
results = input.fetch("paths").map do |events|
  result = nil
  Post.transaction do
    result = replay(events, input.fetch("post"))
    raise ActiveRecord::Rollback
  end
  result
end
puts JSON.generate(results)
