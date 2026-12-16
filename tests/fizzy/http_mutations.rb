# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"
require_relative "refinement"

module HttpMutations
  module_function

  VIEW = "app/views/cards/_card.json.jbuilder"
  FIELD = "internal_note"
  CANARY = "JPL_CANARY_NO_LOG"
  GET_CARD = "取得する"
  JSON_PATH = %w[response body json].freeze

  def run
    root = File.realpath(ENV.fetch("JPL_SCRATCH"))
    app = File.join(root, "fizzy-#{ENV.fetch('JPL_REVISION')}")
    unless ENV["RAILS_ENV"] == "test" && Dir.pwd == app && !File.exist?(".git") &&
        File.realpath(ENV.fetch("TMPDIR")) == File.join(root, "work")
      raise "expected isolated Rails test tree"
    end

    Dir.mktmpdir do |dir|
      measure(dir, "baseline")
      change_token(VIEW, 10, "closed?", "closed?\n  json.#{FIELD} #{CANARY.dump}") do
        measure(dir, "extra-field", extra: true)
      end
      measure(dir, "restored")
    end
  end

  # Never include Rails logs, response bodies or parser excerpts in CI output.
  def parse(raw)
    data = JSON.parse(raw, allow_duplicate_key: false)
    raise "expected an HTTP test object" unless data.is_a?(Hash)
    data
  rescue JSON::ParserError
    raise "invalid HTTP test JSON", cause: nil
  end

  def measure(dir, label, extra: false)
    file = File.join(dir, "#{label}.json")
    log, run = Open3.capture2e({"JPL_HTTP" => file}, "bundle", "exec", "bin/rails", "test",
      File.join(__dir__, "http_test.rb"), "--seed", "42")
    markers = log.lines.grep(/^JPL_HTTP /).map(&:chomp)
    unless run.success? && log.match?(/^1 runs, [1-9]\d* assertions, 0 failures, 0 errors, 0 skips$/) &&
        markers == ["JPL_HTTP rows=12 observations=17"] && File.file?(file)
      raise "#{label}: incomplete Rails HTTP test"
    end
    evidence = parse(File.read(file))
    verify(label, file, extra ? [FIELD] : nil)
    get_cards(evidence, extra)
    check_writes(evidence.fetch("exchanges")) if label == "baseline"
    if label == "baseline"
      nested_control(file, "board")
      nested_control(file, "assignees", 0)
      nested_control(file, "board", follow_up: true)
    end
  end

  # The lifecycle extractor reads Ruby source independently of the HTTP
  # contract. Match by stored state and operation, not by recording order.
  def check_writes(rows)
    raw, _, status = RefinementCheck.extract("--lifecycle")
    raise "lifecycle extraction failed" unless status.success?
    table = parse(raw)
    flags = {0 => false, 1 => true}
    states = table.fetch("states").transform_values do |state|
      %w[完了 保留].to_h { |key| [key, flags.fetch(state.fetch(key))] }
    end
    raise "ambiguous lifecycle states" unless states.size == 3 && states.values.uniq.size == 3
    missing = states.keys.product(%w[完了する 再開する 保留にする])
    rows.each_with_index do |row, index|
      operation = row.fetch("operation")
      next if operation == GET_CARD
      from = states.key(row.fetch("before"))
      unless missing.delete([from, operation])
        raise "unknown or repeated transition at /exchanges/#{index}/before"
      end
      step = AssociationCheck.row(table, from, operation)
      expected = {"after" => states.fetch(step.fetch("to")), "effects" => step.fetch("delta")}
      expected.each do |key, value|
        raise "#{operation}: mismatch at /exchanges/#{index}/#{key}" unless value.eql?(row.fetch(key))
      end
    end
    raise "missing HTTP transitions" unless missing.empty?
    puts "更新9件の操作前後の状態と履歴の増分が、Ruby から抽出した遷移表と一致"
  end

  def get_cards(evidence, extra)
    rows = evidence.fetch("exchanges")
    gets = rows.select { |row| row.fetch("operation") == GET_CARD }
    raise "missing HTTP exchanges" unless rows.size == 12 && gets.size == 3
    observations = evidence.fetch("observations")
    reads = observations.select { |row| row.fetch("operation") == GET_CARD }
    raise "missing HTTP observations" unless observations.size == 17 && reads.size == 9
    cards = (gets + reads).map do |row|
      card = row.dig(*JSON_PATH)
      unless row.dig("request", "method") == "GET" && card.is_a?(Hash) &&
          %w[id closed postponed].all? { |key| card.key?(key) }
        raise "incomplete card response"
      end
      expected = extra ? card[FIELD] == CANARY : !card.key?(FIELD)
      raise "unexpected card projection" unless expected
      card
    end
    states = cards.map { |card| card.values_at("closed", "postponed") }
    raise "missing card states" unless states.uniq.size == 3
    cards
  end

  # Each control starts from pristine evidence and changes only one object.
  def nested_control(baseline, *path, follow_up: false)
    evidence = parse(File.read(baseline))
    object = get_cards(evidence, false).fetch(follow_up ? -1 : 0).dig(*path)
    raise "unexpected nested projection" unless object.is_a?(Hash) && !object.key?(FIELD)
    object[FIELD] = CANARY
    label = follow_up ? "follow-up" : "nested-#{path.first}"
    file = File.join(File.dirname(baseline), "#{label}.json")
    File.write(file, JSON.generate(evidence))
    verify(label, file, [*path.map(&:to_s), FIELD])
  end

  def verify(label, file, extra_path)
    out, err, status = Open3.capture3(ENV.fetch("JPL_BIN"), "refine-http", File.join(__dir__, "http.json"), file)
    raise "#{label}: canary in CLI output" if out.include?(CANARY) || err.include?(CANARY)
    raise "#{label}: unexpected refine-http exit" unless status.exitstatus == (extra_path ? 1 : 0)
    result = parse(out)
    if extra_path
      path = JSON_PATH + extra_path
      pointer = "/#{path.join('/')}"
      expected = ["不一致", GET_CARD, path, "unexpected_key"]
      unless result.values_at("status", "operation", "path", "reason") == expected && !JSON.generate(result).include?(CANARY)
        raise "#{label}: expected unexpected_key at #{pointer}"
      end
      puts "#{label}  #{GET_CARD}  仕様にない項目を検出  #{pointer}"
    else
      raise "#{label}: incomplete HTTP check" unless result == {"status" => "一致", "states" => 3, "exchanges" => 12, "observations" => 17}
      puts "#{label}  HTTP の全12通りと準備・再取得の17件が仕様と一致"
    end
  end
end
