import Japanese2Lean.Explore
import Japanese2Lean.Replay

namespace J2l.Machine
open Lean (Json toJson)

private structure Mutation where
  description : String
  transitions : List Edge
  advance : Edge → Env → Env

-- Change the transition function only. Keep every assertion, including rollback checks.
private def mutations (m : Model) : List Mutation := Id.run do
  let es := edges m
  let mut result := []
  for (e,i) in es.zipIdx do
    if e.label.endsWith "（取消）" then
      if let some commit := es[i-1]? then
        let leak := {e with next := commit.next}
        result := Mutation.mk s!"{e.label}でも更新を残す" (es.set i leak) applyUpdates :: result
      continue
    let twice := fun a xs =>
      let ys := applyUpdates a xs
      if a.label == e.label then applyUpdates a ys else ys
    result := Mutation.mk s!"{e.label}の更新を二度実行" es twice :: result
    for (x,j) in e.next.zipIdx do
      if let .input k := x then
        if k == j then continue
      let name := (m.fields[j]?.map (·.name)).getD ""
      let skipped := {e with next := e.next.set j (.input j)}
      result := Mutation.mk s!"{e.label}で{name}の更新を省略" (es.set i skipped) applyUpdates :: result
    for (guard,j) in e.guards.zipIdx do
      let invert := {guard with tree := .neg guard.tree}
      let changed := es.map fun a =>
        if a.label == e.label || a.label == e.label ++ "（取消）" then
          {a with guards := a.guards.set j invert}
        else a
      result := Mutation.mk s!"{e.label}の{guard.line}行目の前提を反転" changed applyUpdates :: result
  return result.reverse

private def outcome (e : Edge) (xs : Env) (advance : Edge → Env → Env := applyUpdates) : Option Env :=
  if e.guards.all (·.eval xs) then some (advance e xs) else none

-- A first difference must occur at a state reachable in the original graph.
private def difference (g : Graph) (es : List Edge) (change : Mutation) : Option Json := Id.run do
  for v in g do
    for a in es, b in change.transitions do
      let before := outcome a v.state
      let after := outcome b v.state change.advance
      if before != after then
        return some <| Json.mkObj [("steps", toJson (v.path ++ [a.label])),
          ("from", toJson v.state), ("original", toJson before), ("mutated", toJson after)]
  return none

private def unused (c : Condition) (values : List Env) : Bool :=
  match c.tree with
  | .implies p _ => !values.any (fun xs => p.eval xs)
  | _ => false

private def diagnostics (m : Model) (g : Graph) : List String := Id.run do
  let mut warnings := []
  if let some path := cycleWitness g none then warnings := s!"循環 {path}" :: warnings
  for v in g do
    if v.outgoing.isEmpty then warnings := s!"停止状態 {v.state}" :: warnings
  for c in m.invariants ++ m.recurring do
    if unused c (g.toList.map (·.state)) then
      warnings := s!"{c.line}行目の「ならば」の前提が一度も成立しません" :: warnings
  for e in edges m do
    let pairs := g.toList.filterMap fun v => (outcome e v.state).map (v.state ++ ·)
    if pairs.isEmpty then warnings := s!"到達不能 {e.label}" :: warnings
    for c in e.post do
      if unused c pairs then
        warnings := s!"{c.line}行目の「ならば」の前提が一度も成立しません" :: warnings
  return warnings.reverse

private def coverage (m : Model) (g : Graph) (input : Option (Trace m)) : Json := Id.run do
  let mut seen := []
  if let some t := input then
    let mut xs := t.initial
    for step in t.steps do
      seen := (xs, step.operation) :: seen
      xs := step.after
  let mut missing := #[]
  let mut total := 0
  for v in g do
    for (op,_) in v.outgoing do
      total := total + 1
      unless seen.contains (v.state,op) do
        missing := missing.push (v.path ++ [op])
  return Json.mkObj [("states", toJson g.size), ("transitions", toJson total),
    ("matched", if input.isSome then toJson (total - missing.size) else Json.null),
    ("unobserved", toJson missing), ("warnings", toJson (diagnostics m g))]

-- Greedy cover, with stable source-order tie breaking.
private def selectLines (lines : List Nat) (rows : List (List Nat)) : List Nat := Id.run do
  let mut remaining := rows
  let mut chosen := []
  for _ in lines do
    if remaining.isEmpty then break
    let mut best := 0
    let mut count := 0
    for line in lines do
      let n := remaining.countP (·.contains line)
      if n > count then
        best := line
        count := n
    chosen := best :: chosen
    remaining := remaining.filter (!·.contains best)
  return chosen.reverse

private def evaluate (m : Model) (g : Graph) : Except String Json := do
  let es := edges m
  let mut rows := #[]
  let mut detected := []
  let mut unique := []
  let mut survived := 0
  let mut equivalent := 0
  let mut unknown := 0
  for change in mutations m do
    let diff := difference g es change
    let mut hits := []
    let mut complete := true
    let mut status := "同等"
    if diff.isNone then
      equivalent := equivalent + 1
    else
      let r ← search m change.transitions true change.advance
      complete := r.complete
      hits := r.violations
      if r.complete then
        for c in m.recurring do
          if (avoidingCycle r.graph c).isSome then hits := c.line :: hits
      if !hits.isEmpty then
        status := "検出"
        detected := hits :: detected
        if r.complete && hits.length == 1 then unique := hits ++ unique
      else if r.complete then
        status := "未検出"
        survived := survived + 1
      else
        status := "判定不能"
        unknown := unknown + 1
    rows := rows.push <| Json.mkObj [("change", toJson change.description),
      ("complete", toJson complete), ("status", toJson status), ("difference", toJson diff), ("lines", toJson hits)]
  let properties := (m.invariants ++ m.recurring ++ es.flatMap (·.post)).mergeSort (fun a b => a.line ≤ b.line)
  let counts := properties.map fun c => Json.mkObj [
    ("line", toJson c.line), ("condition", toJson c.source),
    ("detected", toJson (detected.countP (·.contains c.line))),
    ("unique", toJson (unique.count c.line))]
  let n := detected.length + survived
  return Json.mkObj [("generated", toJson rows.size), ("detected", toJson detected.length),
    ("survived", toJson survived), ("equivalent", toJson equivalent), ("unknown", toJson unknown),
    ("percent", if n == 0 then Json.null else toJson (100 * detected.length / n)),
    ("properties", toJson counts), ("cover", toJson (selectLines (properties.map (·.line)) detected)),
    ("mutations", toJson rows)]

def assess (m : Model) (input : Option String) : IO UInt32 := do
  let result := explore m
  let .ok g := result | do
    if let .error msg := result then IO.eprintln msg
    return 1
  for c in m.recurring do
    if let some path := avoidingCycle g c then
      IO.eprintln s!"反例あり　{c.line}行目 常にいずれ {c.source}\n{path}"
      return 1
  let trace ← input.mapM fun src => IO.ofExcept (readTrace m src)
  if let some t := trace then
    let (ok, report) ← IO.ofExcept (compareRecorded m t)
    unless ok do
      IO.eprintln report.compress
      return 1
  let model := coverage m g trace
  let proof ← prove (inductionCode m)
  let score ← IO.ofExcept (evaluate m g)
  IO.println (Json.mkObj [("induction", toJson (if proof then "証明済み" else "未証明")),
    ("fields", toJson (m.fields.map (·.name))), ("model", model), ("assessment", score)]).pretty
  return if proof then 0 else 1

end J2l.Machine
