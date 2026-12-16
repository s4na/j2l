import Japanese2Lean.Verifier
import Lean.Data.Json

namespace Jpl
open Lean (Json toJson)

-- The adapters may suggest boundaries, but never supply expected results.
def casesJson (s : Spec) (action : String) (hints : List String) : IO String := do
  let some (_, e, _) := s.actions.find? (·.1 == action)
    | throw (IO.userError s!"操作「{action}」がありません")
  let extra ← hints.mapM fun t => do
    let some n := t.toInt? | throw (IO.userError "境界値には整数を指定してください")
    pure n
  let report ← verify s
  unless report.success do
    throw (IO.userError s!"仕様を検証できませんでした。{report.status}")
  let base := (samples s).filter s.accepts
  let more := if extra.isEmpty then [] else (samples s extra).filter s.accepts
  let rows := base ++ more.filter (fun xs => !base.contains xs)
  let inputs := s.inputs.map fun x => Json.mkObj [
    ("name", toJson x.name), ("kind", toJson (if x.flag then "bool" else "int")),
    ("unit", toJson x.unit)]
  let cases := rows.map fun xs => Json.mkObj [
    ("args", toJson (xs.map toString)), ("expected", toJson (toString (e.eval xs)))]
  return (Json.mkObj [("version", toJson 1), ("spec", toJson s.title),
    ("action", toJson action), ("inputs", toJson inputs), ("cases", toJson cases)]).compress
end Jpl
