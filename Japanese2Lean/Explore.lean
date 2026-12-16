import Japanese2Lean.Machine
import Lean.Data.Json

namespace Jpl.Machine
open Lean (Json toJson)

structure Visit where
  state : Env
  path : List String
  outgoing : List (String × Nat) := []
  deriving Inhabited

abbrev Graph := Array Visit

private def route (path : List String) : String :=
  String.intercalate " → " ("初期" :: path)

private def violation (c : Condition) (path : List String) (xs : Env) : String :=
  s!"反例あり　{c.line}行目 {c.source}\n{route path}　状態 {xs}"

-- Breadth-first search retains one shortest route to each distinct state.
def explore (m : Model) : Except String Graph := do
  for c in m.invariants do
    unless c.eval m.initial do throw (violation c [] m.initial)
  let mut graph : Graph := #[⟨m.initial, [], []⟩]
  let transitions := edges m
  for i in [:512] do
    if i ≥ graph.size then break
    let v := graph[i]!
    let mut outgoing := []
    for e in transitions do
      unless e.guards.all (·.eval v.state) do continue
      let ys := e.next.map (·.eval v.state)
      let path := v.path ++ [e.label]
      for c in e.post do
        unless c.eval (v.state ++ ys) do throw (violation c path ys)
      for c in m.invariants do
        unless c.eval ys do throw (violation c path ys)
      let j := graph.findIdx (·.state == ys)
      if j == graph.size then
        if j ≥ 512 then throw "探索未完了　512状態を超えました"
        graph := graph.push ⟨ys, path, []⟩
      outgoing := (e.label,j) :: outgoing
    graph := graph.set! i {v with outgoing := outgoing.reverse}
  return graph

-- AG AF p fails iff a reachable cycle avoids p. A stopped state stutters forever.
private def successors (g : Graph) (i : Nat) :=
  if g[i]!.outgoing.isEmpty then [("停止", i)] else g[i]!.outgoing

def avoidingCycle (g : Graph) (c : Condition) : Option String := Id.run do
  let mut bad := (List.range g.size).filter fun i => !c.eval g[i]!.state
  for _ in [:g.size] do
    let remaining := bad.filter fun i => (successors g i).any fun (_,j) => bad.contains j
    if bad.length == remaining.length then break
    bad := remaining
  let some start := bad.head? | return none
  let mut i := start
  let mut seen : List (Nat × Nat) := []
  let mut labels := g[i]!.path
  for _ in [:g.size+1] do
    if let some (_,k) := seen.find? (·.1 == i) then
      return some (route (labels.take k) ++ " → 繰り返し[" ++ String.intercalate " → " (labels.drop k) ++ "]")
    seen := (i,labels.length) :: seen
    let some (name,j) := (successors g i).find? (fun (_,t) => bad.contains t) | unreachable!
    labels := labels ++ [name]
    i := j
  unreachable!

private def traces (g : Graph) : Json :=
  toJson (g.toList.flatMap fun v => v.outgoing.map fun (name,j) =>
    Json.mkObj [("steps", toJson (v.path ++ [name])), ("state", toJson (g[j]!.state.map toString))])

def check (m : Model) (json : Bool) : IO UInt32 := do
  let graph := explore m
  if let .error msg := graph then
    IO.eprintln msg
    return 1
  let .ok g := graph | return 1
  for c in m.recurring do
    if let some path := avoidingCycle g c then
      IO.eprintln s!"反例あり　{c.line}行目 常にいずれ {c.source}\n{path}"
      return 1
  let labels := g.toList.flatMap fun v => v.outgoing.map Prod.fst
  for e in edges m do
    unless labels.contains e.label do
      IO.eprintln s!"到達不能　{e.label}"
      return 1
  unless ← prove (inductionCode m) do
    IO.eprintln "未証明　不変条件または事後条件の帰納的証明に失敗しました"
    return 1
  if json then IO.println (traces g).compress
  else
    IO.println s!"{m.title}　不変条件・事後条件を証明済み　{g.size}状態 {labels.length}遷移"
    for c in m.recurring do IO.println s!"全到達状態で確認　常にいずれ {c.source}"
  return 0
end Jpl.Machine
