# frozen_string_literal: true

require "json"
require "open3"

# Compare the full extracted machine with Lean's interpretation of the
# source instructions, including state changes hidden by a specification.
module AssociationCheck
  module_function

  def verify(label, program, machine, expected: 0, rows: nil)
    out, err, status = Open3.capture3(ENV.fetch("JPL_ASSOCIATIONS"), program, machine)
    unless status.exitstatus == expected
      raise "#{label}: expected exit #{expected}, got #{status.exitstatus}: #{out} #{err}"
    end
    return if expected == 2

    result = JSON.parse(out)
    if expected == 1
      raise "#{label}: #{out}" unless result.fetch("status") == "不一致"
    elsif result.values_at("status", "states", "transitions") != ["一致", 3, rows]
      raise "#{label}: #{out}"
    end
  end

  def row(table, from, operation)
    matches = table.fetch("transitions").select { |t| t.values_at("from", "operation") == [from, operation] }
    raise "expected one transition: #{from} #{operation}" unless matches.one?
    matches.first
  end

  def changed(source, name)
    data = JSON.parse(File.read(source))
    yield data
    path = File.join(File.dirname(source), "#{name}.json")
    File.write(path, JSON.generate(data))
    path
  end

  def controls(program, machine)
    cleared = changed(machine, "cleared") do |table|
      row(table, "postponed", "保留にする")["to"] = "postponed"
      row(table, "closed", "保留にする").fetch("delta").merge!("再開履歴" => 1, "履歴合計" => 2)
    end
    display = changed(machine, "display") do |table|
      table.fetch("states").fetch("postponed")["保留表示"] = 0
    end
    rollback = changed(machine, "rollback") do |table|
      row(table, "open", "完了する（取消）").fetch("delta").merge!("完了履歴" => 1, "履歴合計" => 1)
    end
    [cleared, display, rollback].each { |path| verify(File.basename(path), program, path, expected: 1) }
    unknown = changed(program, "unknown") { |source| source.fetch("actions").fetch("postpone") << ["unknown"] }
    verify("unknown instruction", unknown, machine, expected: 2)
    puts "Lean が関連のキャッシュ、表示、取消時の履歴の差を検出し、未対応の命令を拒否"
  end

  def check(label, model, program, machine)
    rows = model == :history ? 12 : 18
    verify(label, program, machine, rows: rows)
    puts "#{label} #{model}  Lean の計算と遷移表が#{rows}件すべて一致"
    return unless model == :lifecycle

    if label == "baseline"
      controls(program, machine)
      # Each check has a separate temporary directory. Retain just the two
      # original inputs until the actual reload variant is extracted.
      @original = [File.read(program), File.read(machine)]
    elsif label == "reload"
      raise "missing baseline before reload" unless @original
      dir = File.dirname(machine)
      original_program = File.join(dir, "original-program.json")
      original_machine = File.join(dir, "original-machine.json")
      File.write(original_program, @original.first)
      File.write(original_machine, @original.last)
      verify("original source, reload table", original_program, machine, expected: 1)
      verify("reload source, original table", program, original_machine, expected: 1)
      puts "reload の追加前後で命令列と遷移表を入れ替え、両方の不一致を検出"
    end
  end
end
