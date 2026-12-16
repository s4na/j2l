import Japanese2Lean.AssociationTable
import Lean.Data.Json

/- Only this adapter knows the application vocabulary and the restricted
   Ripper syntax. It receives no table values while compiling the program. -/
open Lean (Json)
open Jpl.Association

namespace Fizzy

private abbrev Result := Except String

private def keys (obj : Json) (names : List String) : Result Unit := do
  let fields ← obj.getObj?
  unless fields.size == names.length && names.all fields.contains do
    throw s!"必要な項目を確認してください {names}"

private def named {α : Type} (defs : List (String × α)) (name : String) : Result α := do
  let some value := defs.lookup name | throw s!"未定義の名前です {name}"
  return value

private def association (name : String) : Result String := do
  unless name == "closure" || name == "not_now" do throw s!"未対応の関連です {name}"
  return name

private abbrev Preds := List (String × Pred)
private abbrev Methods := List (String × Cmd)

-- All predicate references must be declared before use. Do not specialize
-- a predicate on any of the concrete states while reading the program.
private def predicate (defs : Preds) : Nat → Json → Result Pred
  | 0, _ => .error "条件式が深すぎます"
  | n+1, expr => do
    match expr with
    | .arr #[.str "call", .arr #[.str "vcall", .str key], .str ".", .str "present?"] =>
      return .present (← association key)
    | .arr #[.str "method_add_arg", .arr #[.str "fcall", .str name], .arr #[]] =>
      named defs name
    | .arr #[.str "unary", .str "!", x] => return .neg (← predicate defs n x)
    | .arr #[.str "binary", l, .str "&&", r] =>
      return .both (← predicate defs n l) (← predicate defs n r)
    | .arr #[.str "binary", l, .str "||", r] =>
      return .either (← predicate defs n l) (← predicate defs n r)
    | _ => throw "未対応の条件式です"

-- Inline the finite, acyclic method graph at the call site. Nested
-- transactions share the current card and the outer transaction's outcome.
private def body (preds : Preds) (methods : Methods) (events : List String) :
    Nat → Json → Result Cmd
  | 0, _ => .error "処理の入れ子が深すぎます"
  | n+1, data => do
    let mut result := Cmd.skip
    for item in ← data.getArr? do
      let cmd : Cmd ← match item with
        | .arr #[.str "skip"] => pure .skip
        | .arr #[.str "reload"] => pure .reload
        | .arr #[.str "call", .str name] => named methods name
        | .arr #[.str "remove", .str key] => do pure (.destroy (← association key))
        | .arr #[.str "create", .str key] => do pure (.create (← association key))
        | .arr #[.str "event", .str name] => do
          unless events.contains name do throw s!"未対応の履歴です {name}"
          pure (.emit name)
        | .arr #[.str guard, cond, nested] => do
          let p ← predicate preds 64 cond
          let child ← body preds methods events n nested
          match guard with
          | "if" => pure (.branch p child .skip)
          | "unless" => pure (.branch p .skip child)
          | _ => throw s!"未対応の分岐です {guard}"
        | _ => throw "未対応の命令です"
      result := .seq result cmd
    return result

structure Schema where
  initial : String
  controls : List (String × List String)
  fields : List String
  counters : List String

def decodeProgram (data : Json) : Result (Program × Schema) := do
  keys data ["mode", "predicates", "actions", "dispatch", "display"]
  let lifecycle ← match ← (← data.getObjVal? "mode").getStr? with
    | "history" => pure false
    | "lifecycle" => pure true
    | _ => throw "検証モードを確認してください"
  let predNames := ["closed?", "open?", "postponed?"]
  let methods := ["close", "reopen"] ++
    (if lifecycle then ["resume", "send_back_to_triage", "postpone"] else [])
  let events := ["完了履歴", "再開履歴"] ++ (if lifecycle then ["保留履歴"] else [])
  let operations := ["完了する", "再開する"] ++ (if lifecycle then ["保留にする"] else [])
  let views := ["完了表示"] ++ (if lifecycle then ["保留表示"] else [])
  let conditions ← data.getObjVal? "predicates"
  let instructions ← data.getObjVal? "actions"
  let dispatch ← data.getObjVal? "dispatch"
  let display ← data.getObjVal? "display"
  keys conditions predNames
  keys instructions methods
  keys dispatch operations
  keys display views
  let mut preds : Preds := [("published?", .lit true)]
  for name in predNames do
    let p ← predicate preds 64 (← conditions.getObjVal? name)
    preds := (name, p) :: preds
  let mut cmds : Methods := []
  for name in methods do
    let cmd ← body preds cmds events 32 (← instructions.getObjVal? name)
    cmds := (name, cmd) :: cmds
  let mut actions := #[]
  for label in operations do
    let name ← (← dispatch.getObjVal? label).getStr?
    unless ["close", "reopen", "postpone"].contains name do throw "未対応の呼び出しです"
    let cmd ← named cmds name
    actions := (actions.push (Action.mk label cmd false)).push (Action.mk (label ++ "（取消）") cmd true)
  let mut fields := [("完了", Pred.present "closure")]
  if lifecycle then fields := fields ++ [("保留", .present "not_now")]
  for name in views do
    let method ← (← display.getObjVal? name).getStr?
    unless ["closed?", "postponed?"].contains method do throw "未対応の表示項目です"
    fields := fields ++ [(name, ← named preds method)]
  let schema : Schema := {
    initial := if lifecycle then "open" else "postponed"
    controls := [("open", []), ("postponed", ["not_now"]), ("closed", ["closure"])]
    fields := fields.map Prod.fst
    counters := events ++ ["履歴合計"]
  }
  return (⟨actions.toList, fields.map Prod.snd, events.map some ++ [none]⟩, schema)

def decodeTable (schema : Schema) (data : Json) : Result Table := do
  keys data ["initial", "states", "counters", "transitions"]
  unless (← (← data.getObjVal? "initial").getStr?) == schema.initial do throw "初期状態が異なります"
  let counters ← (← (← data.getObjVal? "counters").getArr?).toList.mapM Json.getStr?
  unless counters == schema.counters do throw "履歴の項目が異なります"
  let controls ← data.getObjVal? "states"
  keys controls (schema.controls.map Prod.fst)
  let states ← schema.controls.mapM fun (name, present) => do
    let vals ← controls.getObjVal? name
    keys vals schema.fields
    let observed ← schema.fields.mapM fun key => do
      match ← (← vals.getObjVal? key).getNat? with
      | 0 => pure false
      | 1 => pure true
      | _ => throw "状態は0か1を指定してください"
    return Control.mk name present observed
  let rows ← (← (← data.getObjVal? "transitions").getArr?).toList.mapM fun row => do
    keys row ["from", "operation", "to", "delta"]
    let delta ← row.getObjVal? "delta"
    keys delta counters
    let amounts ← counters.mapM fun key => do (← delta.getObjVal? key).getNat?
    let field := fun key => do (← row.getObjVal? key).getStr?
    return Row.mk (← field "from") (← field "operation") (← field "to") amounts
  return ⟨states, rows⟩

def check (source table : String) : Result (Bool × Json) := do
  let (p, schema) ← decodeProgram (← Json.parse source)
  let t ← decodeTable schema (← Json.parse table)
  if checkTable p t then
    return (true, Json.mkObj [("status", "一致"), ("states", Lean.toJson t.states.length),
      ("transitions", Lean.toJson t.rows.length)])
  return (false, Json.mkObj [("status", "不一致")])

end Fizzy

def main (args : List String) : IO UInt32 := do
  try
    let [program, table] := args | throw (IO.userError "使い方  fizzy_associations PROGRAM.json MACHINE.json")
    let (ok, result) ← IO.ofExcept (Fizzy.check (← IO.FS.readFile program) (← IO.FS.readFile table))
    IO.println result.compress
    return if ok then 0 else 1
  catch e =>
    IO.eprintln e
    return 2
