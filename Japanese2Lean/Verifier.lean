import Japanese2Lean.Parser
import Japanese2Lean.Semantics

namespace J2l

-- Only decimal numbers, generated identifiers and fixed syntax reach Lean.
private def symbol : Op → String
  | .ge => "≥"
  | .le => "≤"
  | .gt => ">"
  | .lt => "<"
  | .eq => "="
  | .ne => "≠"

def formatNode (varName : Nat → String) {α : Kind} : Node α → String
  | .lit n => s!"({n} : Int)"
  | .input i => varName i
  | .flag i => s!"({varName i} = 1)"
  | .add a b => s!"({formatNode varName a} + {formatNode varName b})"
  | .sub a b => s!"({formatNode varName a} - {formatNode varName b})"
  | .cmp op a b => s!"({formatNode varName a} {symbol op} {formatNode varName b})"
  | .both a b => s!"({formatNode varName a} ∧ {formatNode varName b})"
  | .either a b => s!"({formatNode varName a} ∨ {formatNode varName b})"
  | .implies a b => s!"({formatNode varName a} → {formatNode varName b})"
  | .neg a => s!"(¬ {formatNode varName a})"
  | .choose p a b => s!"(if {formatNode varName p} then {formatNode varName a} else {formatNode varName b})"

def formula {α : Kind} (node : Node α) : String :=
  formatNode (fun i => s!"x{i}") node

private def proposition (c : Condition) := formula c.tree

def proof (s : Spec) (goal : Option Condition) : String := Id.run do
  let mut code := "example"
  for (x,i) in s.inputs.zipIdx do
    code := code ++ s!"\n    (x{i} : Int)"
    if x.flag then code := code ++ s!" (_f{i} : x{i} = 0 ∨ x{i} = 1)"
    if let some n := x.lower then code := code ++ s!" (_b{i} : x{i} ≥ ({n}))"
  for (c,i) in s.assumptions.zipIdx do
    code := code ++ s!"\n    (_h{i} : {proposition c})"
  return code ++ " :\n    " ++ (goal.map proposition).getD "False" ++ " := by\n  omega\n"

def prove (code : String) : IO Bool := do
  let r ← IO.Process.output {cmd := "lean", args := #["--stdin"]} (some code)
  if r.exitCode == 0 then return true
  if r.stdout.contains "omega could not prove" || r.stdout.contains "omega could not find" then
    return false
  throw (IO.userError ("Lean の実行に失敗しました\n" ++ r.stdout ++ r.stderr))

-- Bound the whole search, including specs with many inputs.
def samples (s : Spec) (extra : List Int := []) : List Env := Id.run do
  let seeds := extra ++ (s.inputs.filterMap (·.lower)) ++
    (s.actions.flatMap fun (_,e,_) => e.tree.literals) ++
    ((s.assumptions ++ s.claims).flatMap fun c => c.tree.literals) ++ [0, 1, 2, 3, 10]
  let values := (seeds.flatMap fun n => [n, n-1, n+1]).eraseDups
  let mut rows : List Env := [[]]
  for x in s.inputs do
    let vs := if x.flag then [0, 1] else ((x.lower.toList ++ values).eraseDups.take 32)
    rows := (rows.take ((4096 + vs.length - 1) / vs.length) |>.flatMap fun row =>
      vs.map fun v => row ++ [v]).take 4096
  -- A truncated Cartesian product can leave the first inputs fixed at their lower bounds.
  if rows.length == 4096 then
    let diagonal := (values.take 32).map fun n =>
      s.inputs.map fun x => if x.flag then n % 2 else max n (x.lower.getD n)
    return diagonal ++ rows.take (4096 - diagonal.length)
  return rows

inductive Verdict where
  | proven
  | counter (xs : Env)
  | unknown

def Verdict.label : Verdict → String
  | .proven => "証明済み"
  | .counter _ => "反例あり"
  | .unknown => "未証明"

structure Report where
  witness : Option Env
  inconsistent : Bool
  results : List (Condition × Verdict)

def Report.success (r : Report) : Bool :=
  r.witness.isSome && r.results.all fun (_, v) => v matches .proven

def Report.status (r : Report) : String :=
  if r.inconsistent then "前提矛盾"
  else if r.witness.isNone then "前提を満たす入力を確認できません"
  else if r.success then "証明済み"
  else if r.results.any (fun (_, v) => v matches .counter _) then "反例あり"
  else "未証明"

def verify (s : Spec) : IO Report := do
  let valid := (samples s).filter s.accepts
  if valid.isEmpty then
    return ⟨none, ← prove (proof s none), s.claims.map (·, .unknown)⟩
  let results ← s.claims.mapM fun c => do
    if let some xs := valid.find? (fun xs => !c.eval xs) then
      return (c, Verdict.counter xs)
    let ok ← prove (proof s (some c))
    return (c, if ok then .proven else .unknown)
  return ⟨valid.head?, false, results⟩

def valuesAt (s : Spec) (xs : Env) : List String :=
  ((s.inputs.zip xs).map fun (x,v) => s!"{x.name} = {x.display v}") ++
  (s.actions.map fun (name,e,_) => s!"{name} = {Expr.eval e xs}{e.unit.getD ""}")

end J2l
