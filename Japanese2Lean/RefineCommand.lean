import Japanese2Lean.Refinement
import Std.Data.HashMap

namespace Jpl.Refinement
open Lean (Json toJson)

-- Named concrete states may project to the same model valuation. Keep their
-- identities separate when checking totality and constructing witnesses.
private structure Table (m : Machine.Model) where
  initial : String
  states : List (String × Control)
  counters : List String
  links : List (Link m)

private def requireKeys (object : Json) (names : List String) (label : String) : Except String Unit := do
  let fields ← object.getObj?
  unless fields.size == names.length && names.all fields.contains do
    throw s!"{label} の項目を確認してください。必要な項目は {names} です"

private def readTable (m : Machine.Model) (input : String) : Except String (Table m) := do
  let data ← Json.parse input
  requireKeys data ["initial", "states", "counters", "transitions"] "実装の遷移表"
  let initial ← (← data.getObjVal? "initial").getStr?
  let names := m.fields.map (·.name)
  let counters ← (← (← data.getObjVal? "counters").getArr?).toList.mapM Json.getStr?
  unless counters.eraseDups == counters && counters.all names.contains do
    throw "counters にはモデルにある項目を重複なく指定してください"
  let fixed := names.filter (!counters.contains ·)
  let controls ← (← data.getObjVal? "states").getObj?
  let mut states := #[]
  for (name, state) in controls.toList do
    if name.trimAscii.isEmpty then throw "状態に名前を付けてください"
    requireKeys state fixed name
    let values ← names.mapM fun key => do
      if counters.contains key then return none
      return some (← (← state.getObjVal? key).getInt?)
    states := states.push (name, values)
  let stateMap := Std.HashMap.ofList states.toList
  unless stateMap.contains initial do throw "initial は states にある状態名を指定してください"
  let edges := Machine.edges m
  let byName := Std.HashMap.ofList (edges.attach.map fun e => (e.val.label, e))
  unless byName.size == edges.length do throw "モデルの操作名が重複しています"
  let mut links := #[]
  let mut seen : Std.HashMap (String × String) Unit := {}
  for item in (← (← data.getObjVal? "transitions").getArr?) do
    requireKeys item ["from", "operation", "to", "delta"] "遷移"
    let src ← (← item.getObjVal? "from").getStr?
    let dst ← (← item.getObjVal? "to").getStr?
    let op ← (← item.getObjVal? "operation").getStr?
    let some source := stateMap[src]? | throw s!"遷移元 {src} が未定義です"
    let some target := stateMap[dst]? | throw s!"遷移先 {dst} が未定義です"
    let some resolved := byName[op]? | throw s!"操作 {op} が未定義です"
    if seen.contains (src, op) then throw s!"{src} の操作 {op} が重複しています"
    seen := seen.insert (src, op) ()
    let changes ← item.getObjVal? "delta"
    requireKeys changes counters s!"{src} の操作 {op} の増減"
    let delta ← names.mapM fun key => do
      if !counters.contains key then return 0
      (← changes.getObjVal? key).getInt?
    links := links.push (Link.mk src dst {source, edge := resolved.val, target, delta} resolved.property)
  for (name, _) in states do
    for edge in edges do
      unless seen.contains (name, edge.label) do throw s!"{name} の操作 {edge.label} がありません"
  return ⟨initial, states.toList, counters, links.toList⟩

private def diff? (m : Machine.Model) (src op : String) (path : List String)
    (expected actual : Env) : Option Json := Id.run do
  for f in m.fields, x in expected, y in actual do
    if x != y then
      return some <| Json.mkObj [("status", "不一致"), ("from", src), ("operation", op),
        ("steps", toJson path), ("field", f.name), ("expected", toJson x), ("actual", toJson y)]
  return none

-- Only report a mismatch when a concrete path witnesses it. Visiting one path
-- per control state is diagnostic only: it is never a sufficient proof.
private def witness? (m : Machine.Model) (t : Table m) : Option Json := Id.run do
  let mut queue : Array (String × Env × List String) := #[(t.initial, m.initial, [])]
  let mut failures := #[]
  let mut seen := [t.initial]
  for i in [:t.states.length] do
    let some (src, before, path) := queue[i]? | break
    for link in t.links do
      if link.src != src then continue
      let edge := link.row.edge
      let nextPath := edge.label :: path
      unless edge.guards.all (·.eval before) do
        failures := failures.push <| Json.mkObj [("status", "不一致"), ("from", src), ("operation", edge.label),
          ("steps", toJson nextPath.reverse), ("reason", "前提不成立")]
        continue
      let expected := edge.next.map (·.eval before)
      let actual := advance link.row before
      if let some d := diff? m src edge.label nextPath.reverse expected actual then
        failures := failures.push d
        continue
      unless seen.contains link.dst do
        seen := link.dst :: seen
        queue := queue.push (link.dst, actual, nextPath)
  let some first := failures[0]? | return none
  if failures.size == 1 then return some first
  let .obj obj := first | return some first
  return some (.obj (obj.insert "additional" (.arr (failures.extract 1 failures.size))))

private def unknown (reason : String) : Json :=
  Json.mkObj [("status", "未証明"), ("reason", reason)]

def refine (m : Machine.Model) (input : String) : IO (Bool × Json) := do
  unless m.recurring.isEmpty do
    throw (IO.userError "refine は安全性の検査用です。「常にいずれ」は対象外です")
  let t ← IO.ofExcept (readTable m input)
  unless ← prove (Machine.inductionCode m) do
    return (false, unknown "モデルの不変条件または事後条件を証明できません")
  let some initial := t.states.lookup t.initial | throw (IO.userError "初期状態がありません")
  if let some d := diff? m t.initial "初期" [] m.initial (initial.map (·.getD 0)) then
    return (false, d)
  unless certify m t.states t.links do
    let some bad := t.links.find? (!checkRow ·.row)
      | throw (IO.userError "遷移表の状態と操作の対応を確認してください")
    if let some d := witness? m t then return (false, d)
    return (false, unknown s!"{bad.src} の {bad.row.edge.label} をすべてのカウンター値について照合できません")
  let entries := t.states.filterMap fun (name, values) =>
    if values.map (·.getD 0) == m.initial then some name else none
  return (true, Json.mkObj [("status", "条件付きで証明済み"), ("initialStates", toJson entries),
    ("states", toJson t.states.length), ("transitions", toJson t.links.length),
    ("counters", toJson t.counters.length)])

end Jpl.Refinement
