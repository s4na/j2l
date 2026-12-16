# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "association_check"

module RefinementCheck
  module_function

  # Discrepancies between the pinned revision and our candidate specification.
  # The expected values below are independent of both extraction and Rails.
  REOPEN_TWICE = ["closed", %w[完了する 保留にする], "再開履歴", 1, 2].freeze
  LOST_POSTPONEMENT = ["postponed", %w[保留にする 保留にする], "保留", 1, 0].freeze
  ORIGINAL = [REOPEN_TWICE, LOST_POSTPONEMENT].freeze

  def extract(*options)
    Open3.capture3(RbConfig.ruby, File.join(__dir__, "extract.rb"), *options)
  end

  def reject_unknown
    [[], %w[--program]].each do |options|
      raw, err, status = extract(*options)
      unless status.exitstatus == 2 && raw.empty? && err.include?("unknown predicate")
        raise "unexpected result for unsupported predicate: #{err}"
      end
    end
    puts "未対応の条件式では命令列も遷移表も出力しません"
  end

  # Only jpl needs Lean. Keep the Rails process on the isolated PATH.
  def compare(label, model, file, differences)
    path = [ENV.fetch("JPL_LEAN_BIN"), ENV.fetch("PATH")].join(File::PATH_SEPARATOR)
    out, err, status = Open3.capture3({"PATH" => path}, ENV.fetch("JPL_BIN"), "refine",
      File.join(__dir__, "#{model}.jpl"), file, chdir: __dir__)
    raise "#{label}: unexpected exit: #{out} #{err}" unless status.exitstatus == (differences.empty? ? 0 : 1)
    verdict = JSON.parse(out)
    if differences.empty?
      starts, rows, counters = model == :history ? [%w[open postponed], 12, 3] : [%w[open], 18, 4]
      raise "#{label}: #{out}" unless verdict == {"status" => "条件付きで証明済み",
        "initialStates" => starts, "states" => 3, "transitions" => rows, "counters" => counters}
    else
      reports = [verdict, *verdict.fetch("additional", [])]
      # For the original mutations only the first failing field was specified.
      reports = reports.take(1) if model == :history
      actual = reports.map do |report|
        raise "#{label}: #{out}" unless report.fetch("status") == "不一致"
        %w[from steps field expected actual].map { |key| report.fetch(key) }
      end
      raise "#{label}: #{out}" unless actual == differences
    end
    puts "#{label} refine #{model} #{out.strip}"
  end

  def observe(label, file, differences)
    dir = File.dirname(file)
    log, run = Open3.capture2e({"JPL_MACHINE" => file, "JPL_OBSERVATIONS" => dir},
      "bundle", "exec", "bin/rails", "test", File.join(__dir__, "refinement_test.rb"), "--seed", "42")
    unless run.success? && log.match?(/^1 runs, \d+ assertions, 0 failures, 0 errors, 0 skips/) &&
        log.match?(/^JPL_REFINEMENT rows=36$/)
      raise "incomplete refinement check\n#{log}"
    end
    puts "#{label} 遷移表と Rails の実行結果が36件すべて一致"
    %w[close-postpone double-postpone].zip(ORIGINAL).each do |name, witness|
      trace = File.join(dir, "#{name}.json")
      operations = JSON.parse(File.read(trace)).fetch("steps").map { |s| s.fetch("operation") }
      raise "unexpected operations" unless operations == witness[1]
      out, err, status = Open3.capture3(ENV.fetch("JPL_BIN"), "replay", File.join(__dir__, "lifecycle.jpl"), trace)
      failed = differences.include?(witness)
      raise "#{label}: replay error #{out} #{err}" unless status.exitstatus == (failed ? 1 : 0)
      expected = if failed
        {"status" => "不一致", "step" => 2, "operation" => witness[1].last,
          "field" => witness[2], "expected" => witness[3], "actual" => witness[4]}
      else
        {"status" => "一致", "steps" => 2}
      end
      raise "#{label}: #{out}" unless JSON.parse(out) == expected
      puts "#{label} replay #{name} #{out.strip}"
    end
  end

  # Change only the hidden destination on a passing table. The history
  # model observes no difference. The lifecycle model must give a witness.
  def check_projection(model, program, machine)
    file = AssociationCheck.changed(machine, "projection") do |table|
      row = AssociationCheck.row(table, "postponed", "再開する")
      raise "unexpected reopen target" unless row.fetch("to") == "postponed"
      row["to"] = "open"
    end
    AssociationCheck.verify("projection #{model}", program, file, expected: 1)
    puts "projection #{model}  Lean が遷移先の変更を検出"
    witness = ["postponed", %w[保留にする 再開する], "保留", 1, 0]
    compare("projection", model, file, model == :lifecycle ? [witness] : [])
  end

  def extract_to(path, *options)
    raw, err, status = extract(*options)
    raise "extraction failed: #{err}" unless status.success?
    File.write(path, raw)
    path
  end

  def check(label, model: :history, differences: [], live: false, projection: false)
    options = model == :lifecycle ? ["--lifecycle"] : []
    Dir.mktmpdir do |dir|
      file = extract_to(File.join(dir, "machine.json"), *options)
      program = extract_to(File.join(dir, "program.json"), "--program", *options)
      AssociationCheck.check(label, model, program, file)
      compare(label, model, file, differences)
      observe(label, file, differences) if live
      check_projection(model, program, file) if projection
    end
  end
end
