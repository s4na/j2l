# Runs only in the temporary, checksum-pinned Rails tree prepared by test.sh.
# Each change is one Ripper token. No application source is kept here.
require "json"
require "open3"
require "ripper"
require "tmpdir"
require_relative "refinement"
require_relative "http_mutations"

STDOUT.sync = true
ROOT = File.realpath(ENV.fetch("J2L_SCRATCH"))
APP = File.join(ROOT, "fizzy-#{ENV.fetch('J2L_REVISION')}")
abort "expected isolated Rails test tree" unless ENV["RAILS_ENV"] == "test" &&
  Dir.pwd == APP && !File.exist?(".git") && File.realpath(ENV.fetch("TMPDIR")) == File.join(ROOT, "work")

MODELS = {"contents" => 4, "edit" => 4, "sharing" => 4, "history" => 6}.freeze
CLOSEABLE = "app/models/card/closeable.rb"
# Evidence to require: scenario, first differing step, field, expected and actual values.
CHANGES = [
  ["draft-or", "app/models/card.rb", 83, "||", "&&", ["contents", 1, "入力済み", 1, 0]],
  ["role-or", "app/models/user/role.rb", 30, "||", "&&", ["edit", 1, "更新成功", 1, 0]],
  ["grant-empty", "app/models/board/accessible.rb", 8, "granted", "[]", ["sharing", 1, "閲覧権限", 1, 0]],
  ["close-guard", CLOSEABLE, 32, "unless", "if", ["history", 1, "完了", 1, 0]],
  ["event-kind", CLOSEABLE, 36, "closed", "reopened", ["history", 1, "完了履歴", 1, 0]],
  ["view-state", "app/views/cards/_card.json.jbuilder", 10, "closed?", "postponed?", ["history", 1, "完了表示", 1, 0]],
  ["reopen-guard", CLOSEABLE, 42, "if", "unless", ["history", 4, "完了", 0, 1]]
].freeze

# Attribute a detection to the original suite only if the relevant tests
# failed. A failure of a different contract would distort the comparison.
EXPECTED_FAILURES = {
  "grant-empty" => %w[board],
  "close-guard" => %w[every rolling],
  "event-kind" => %w[every rolling],
  "view-state" => %w[every],
  "reopen-guard" => %w[every]
}.freeze

def change_token(file, line, old, replacement)
  raise "unexpected source path" unless File.realpath(file) == File.join(APP, file)
  source = File.read(file)
  matches = Ripper.lex(source).select { |pos, _, text, _| pos.first == line && text == old }
  raise "mutation site changed: #{file}:#{line}" unless matches.one?
  lines = source.lines
  column = matches.first.first.last
  lines[line - 1].bytesplice(column, old.bytesize, replacement)
  modified = lines.join
  raise "not a valid mutation" unless modified != source && Ripper.sexp(modified)
  begin
    File.write(file, modified)
    yield
  ensure
    File.write(file, source)
  end
end

def observe(dir, expected_failures)
  # A fresh Rails process prevents a class or template cached for another
  # implementation from hiding a defect. The runner never receives its name.
  log, status = Open3.capture2e({"J2L_OBSERVATIONS" => dir}, "bundle", "exec", "bin/rails", "test",
    File.join(__dir__, "probes_test.rb"), File.join(__dir__, "contracts_test.rb"), "--seed", "42")
  summary = log.match(/^7 runs, \d+ assertions, (\d+) failures, 0 errors, 0 skips/)
  raise "incomplete Rails run\n#{log}" unless summary
  failures = Integer(summary[1])
  raise "unexpected exit\n#{log}" unless status.exitstatus == (failures.zero? ? 0 : 1)
  # No assertion in a measurement probe is an acceptable mutation detection.
  failed = log.scan(/^J2lContractsTest#test_(board|every|rolling)_/).flatten.sort
  unless failed == expected_failures && failures == failed.size
    raise "unexpected failing tests: #{failed.inspect}\n#{log}"
  end
  raise "invalid measurement\n#{log}" if log.include?("J2lProbesTest#") ||
    !MODELS.keys.all? { |name| File.file?(File.join(dir, "#{name}.json")) }
  failures
end

def measure(label, baseline = nil, wanted = nil)
  Dir.mktmpdir do |dir|
    failures = observe(dir, EXPECTED_FAILURES.fetch(label, []))
    traces = {}
    differences = []
    MODELS.each do |name, count|
      trace = File.join(dir, "#{name}.json")
      traces[name] = JSON.parse(File.read(trace))
      raise "missing observations" unless traces[name].fetch("steps").size == count
      raw, err, status = Open3.capture3(ENV.fetch("J2L_BIN"), "replay", File.join(__dir__, "#{name}.j2l"), trace)
      raise "replay error: #{err}" unless [0, 1].include?(status.exitstatus)
      result = JSON.parse(raw)
      case status.exitstatus
      when 0
        raise "missing verdict" unless result == {"status" => "一致", "steps" => count}
      when 1
        raise "unexpected verdict" unless result.fetch("status") == "不一致"
        differences << [name, *%w[step field expected actual].map { |key| result.fetch(key) }]
      end
    end
    raise "#{label}: expected #{wanted.inspect}, got #{differences.inspect}" unless differences == [wanted].compact
    # On the very same inputs, ordinary snapshot tests also see behavioral changes.
    changed = baseline ? traces.keys.select { |name| traces[name] != baseline.fetch(name) } : []
    raise "unexpected snapshot change: #{changed.inspect}" unless changed == (wanted ? [wanted.first] : [])
    puts "#{label}  既存テストの失敗 #{failures}件  記録の差 #{changed.size}件  Lean #{differences.empty? ? '一致' : differences.first.join(' ')}"
    {traces: traces, existing: failures.positive?, snapshot: changed.any?, replay: differences.any?}
  end
end

baseline = measure("baseline").fetch(:traces)
RefinementCheck.check("baseline", projection: true)
RefinementCheck.check("baseline", model: :lifecycle, differences: RefinementCheck::ORIGINAL, live: true)
# The same four changes to card history also have witnesses in the
# extracted machine. The other models have no source extractor.
witnesses = {
  "close-guard" => ["postponed", ["完了する"], "完了", 1, 0],
  "event-kind" => ["postponed", ["完了する"], "完了履歴", 1, 0],
  "view-state" => ["postponed", [], "完了表示", 0, 1],
  "reopen-guard" => ["postponed", ["再開する"], "再開履歴", 0, 1]
}
results = CHANGES.map do |label, file, line, old, replacement, expected|
  change_token(file, line, old, replacement) do
    RefinementCheck.check(label, differences: [witnesses.fetch(label)]) if expected.first == "history"
    measure(label, baseline, expected)
  end
end
# No previous trace ever closes a postponed card. Run the old tests first,
# then check the source and independently reproduce the extracted behavior.
change_token(CLOSEABLE, 32, "closed?", "closed? || postponed?") do
  measure("postponed-guard", baseline)
  RefinementCheck.check("postponed-guard", differences: [witnesses.fetch("close-guard")])
  lost_close = ["postponed", %w[保留にする 完了する], "完了", 1, 0]
  RefinementCheck.check("postponed-guard", model: :lifecycle, live: true,
    differences: [RefinementCheck::REOPEN_TWICE, lost_close, RefinementCheck::LOST_POSTPONEMENT])
end
# Test the association-cache hypothesis in the disposable source tree.
change_token("app/models/card/postponable.rb", 34, "reopen", "reload\n      reopen") do
  RefinementCheck.check("reload", model: :lifecycle, live: true, projection: true)
end
change_token(CLOSEABLE, 32, "closed?", "closed? || archived?") { RefinementCheck.reject_unknown }
# Evaluate both boolean operands without short-circuiting. Their truth table is unchanged.
change_token("app/models/card.rb", 83, "||", "|") { measure("eager-or-control", baseline) }
measure("restored", baseline)
RefinementCheck.check("restored")
RefinementCheck.check("restored", model: :lifecycle, differences: RefinementCheck::ORIGINAL)
puts "従来の7件の集計（保留中のカードは別に検査）"
{existing: "既存の3テスト", snapshot: "記録の比較", replay: "Lean の操作列照合"}.each do |kind, label|
  puts "#{label}で検出 #{results.count { |r| r.fetch(kind) }}/#{results.size}"
end
HttpMutations.run
