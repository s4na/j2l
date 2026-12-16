# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "tmpdir"

module RefinementCheck
  module_function

  def extract
    Open3.capture3(RbConfig.ruby, File.join(__dir__, "extract.rb"))
  end

  def reject_unknown
    raw, err, status = extract
    unless status.exitstatus == 2 && raw.empty? && err.include?("unknown predicate")
      raise "unexpected result for unsupported predicate: #{err}"
    end
    puts "未対応の条件式では遷移表を出力しません"
  end

  # Read the table from source before running either the checker or Rails.
  # Only jpl needs Lean. Keep the Rails process on the isolated PATH.
  def check(label, difference: nil, live: false)
    raw, err, status = extract
    raise "extraction failed: #{err}" unless status.success?
    Dir.mktmpdir do |dir|
      file = File.join(dir, "machine.json")
      File.write(file, raw)
      path = [ENV.fetch("JPL_LEAN_BIN"), ENV.fetch("PATH")].join(File::PATH_SEPARATOR)
      out, err, status = Open3.capture3({"PATH" => path}, ENV.fetch("JPL_BIN"), "refine",
        File.join(__dir__, "history.jpl"), file, chdir: __dir__)
      raise "#{label}: unexpected exit: #{out} #{err}" unless status.exitstatus == (difference ? 1 : 0)
      verdict = JSON.parse(out)
      if difference
        actual = %w[from steps field expected actual].map { |key| verdict.fetch(key) }
        raise "#{label}: #{out}" unless verdict.fetch("status") == "不一致" && actual == difference
      else
        raise "#{label}: #{out}" unless verdict == {"status" => "条件付きで証明済み",
          "initialStates" => %w[open postponed], "states" => 3, "transitions" => 12, "counters" => 3}
      end
      puts "#{label} refine #{out.strip}"
      if live
        log, run = Open3.capture2e({"JPL_MACHINE" => file}, "bundle", "exec", "bin/rails", "test",
          File.join(__dir__, "refinement_test.rb"), "--seed", "42")
        unless run.success? && log.match?(/^1 runs, \d+ assertions, 0 failures, 0 errors, 0 skips/) &&
            log.match?(/^JPL_REFINEMENT rows=24$/)
          raise "incomplete refinement check\n#{log}"
        end
        puts "#{label} 遷移表と Rails の実行結果が24件すべて一致"
      end
    end
  end
end
