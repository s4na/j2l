import Japanese2Lean.Http
import Japanese2Lean.Replay
import Japanese2Lean.Refinement
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Jpl Jpl.Machine

-- Check the dependencies of the equivalence and refinement theorems, including
-- transitive dependencies. A proof stub or a new axiom must fail the test.
run_cmd do
  for thm in [``Node.eval_iff, ``replay_iff,
      ``Jpl.Http.check_iff, ``Jpl.Http.nested_keys, ``Jpl.Http.rejects_extra_key,
      ``Jpl.Http.inspect_append_iff, ``Jpl.Http.refinement, ``Jpl.Http.all_words,
      ``Jpl.Refinement.checkRow_sound, ``Jpl.Refinement.simulation, ``Jpl.Refinement.all_words] do
    for ax in ← Lean.collectAxioms thm do
      unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
        throwError "unexpected axiom in {thm}: {ax}"

-- The test reads the same models as induct, but checks the balance without
-- consulting either the generated theorem or the model's invariant list.
private def loadHistory (file : String) : IO (Env × Array (List (Node .number))) := do
  let m ← IO.ofExcept (parseModel (← IO.FS.readFile file))
  unless m.fields.map (·.name) == ["完了", "完了履歴", "再開履歴", "履歴合計", "完了表示"] do
    throw <| IO.userError "履歴の観測項目を確認してください"
  let es := edges m
  unless es.map (·.label) == ["完了する", "完了する（取消）", "再開する", "再開する（取消）"] &&
         es.all (·.guards.isEmpty) do
    throw <| IO.userError "履歴の操作を確認してください"
  return (m.initial, (es.map (·.next)).toArray)

private def balanced : Env → Bool
  | [closed, completions, reopens, total, shown] =>
    completions + reopens == total && completions - reopens == closed && closed == shown
  | _ => false

private def firstFailure (file : String) : IO (Option Nat) := do
  let (initial, es) ← loadHistory file
  let mut rng := mkStdGen 42
  for _ in [:1000] do
    let mut s := initial
    for _ in [:64] do
      let (i, next) := randNat rng 0 3
      rng := next
      s := es[i]!.map (·.eval s)
      unless balanced s do throw <| IO.userError "生成した操作列で件数が一致しません"
  let mut s := initial
  for i in [:65537] do
    let e := es[(i % 2) * 2]!
    s := e.map (·.eval s)
    unless balanced s do return some (i + 1)
  return none

def main (args : List String) : IO Unit := do
  let [normal, changed] := args | throw <| IO.userError "expected two models"
  unless (← firstFailure normal) == none && (← firstFailure changed) == some 65537 do
    throw <| IO.userError "集計が止まる境界が想定と異なります"
  IO.println "両モデルとも64操作の1,000列で違反なし。完了と再開を交互に繰り返すと、変更版だけが65,537回目で違反。"
