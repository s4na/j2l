import Japanese2Lean.Machine
import Lean.Data.Json

namespace J2l.Machine
open Lean (Json toJson)

private def readState (m : Model) (data : Json) (step : Nat) : Except String Env := do
  let obj ← data.getObj?.mapError fun _ => s!"操作 {step} の状態をオブジェクトで指定してください"
  unless obj.size == m.fields.length do
    throw s!"操作 {step} の状態の項目をモデルに合わせてください"
  m.fields.mapM fun field => do
    let some value := obj.get? field.name | throw s!"操作 {step} の状態に「{field.name}」がありません"
    value.getInt?.mapError fun _ => s!"操作 {step} の「{field.name}」は整数で指定してください"

/-- Decoding must bind a label to exactly one transition in this model.
    The proof is erased at runtime. -/
structure Observation (m : Model) where
  operation : String
  after : Env
  edge : Edge
  resolved : (edges m).filter (·.label == operation) = [edge]

structure Trace (m : Model) where
  initial : Env
  steps : List (Observation m)
  nonempty : steps ≠ []

-- Validate all observations before comparing. A malformed suffix must not
-- turn an invalid test run into an apparent counterexample.
def readTrace (m : Model) (src : String) : Except String (Trace m) := do
  let data ← Json.parse src
  let obj ← data.getObj?
  unless obj.size == 2 && obj.contains "initial" && obj.contains "steps" do
    throw "実行記録には initial と steps を指定してください"
  let initial ← readState m (← data.getObjVal? "initial") 0
  let rows ← (← data.getObjVal? "steps").getArr?
  let transitions := edges m
  let mut steps : Array (Observation m) := #[]
  for row in rows, i in [:rows.size] do
    let fields ← row.getObj?
    unless fields.size == 2 && fields.contains "operation" && fields.contains "after" do
      throw s!"操作 {i+1} には operation と after を指定してください"
    let label ← (← row.getObjVal? "operation").getStr?
    let measured ← readState m (← row.getObjVal? "after") (i+1)
    match h : transitions.filter (·.label == label) with
    | [edge] => steps := steps.push ⟨label, measured, edge, h⟩
    | [] => throw s!"操作 {i+1} の「{label}」はモデルにありません"
    | _ => throw s!"操作 {i+1} の「{label}」が重複しています"
  let trace := steps.toList
  if h : trace = [] then throw "操作を1件以上記録してください"
  else return ⟨initial, trace, h⟩

private inductive Failure where
  | invalid (reason : String)
  | mismatch (report : Json)

private def mismatch (m : Model) (step : Nat) (operation : String) (expected actual : Env) :
    Failure := Id.run do
  for field in m.fields, x in expected, y in actual do
    if x != y then
      return .mismatch <| Json.mkObj [
        ("status", "不一致"), ("step", toJson step), ("operation", operation),
        ("field", field.name), ("expected", toJson x), ("actual", toJson y)]
  return .invalid s!"操作 {step} の項目数がモデルと一致しません"

private def failed (conditions : List Condition) (state : Env) : Option Condition :=
  conditions.find? (fun c => !c.eval state)

private def invalid (step : Nat) (c : Condition) : Failure :=
  .invalid s!"操作 {step} でモデル自身が {c.line}行目の条件を満たしません。{c.source}"

-- Compute each next state from the model, never from the measurements.
private def runSteps (m : Model) (s : Env) (step : Nat) : List (Observation m) → Option Failure
  | [] => none
  | o :: rest =>
    let e := o.edge
    let after := e.next.map (·.eval s)
    match failed e.guards s with
    | some guard => some <| .mismatch <| Json.mkObj [
        ("status", "不一致"), ("step", toJson step), ("operation", o.operation),
        ("reason", "前提不成立"), ("line", toJson guard.line)]
    | none =>
      match failed e.post (s ++ after) with
      | some c => some (invalid step c)
      | none =>
        match failed m.invariants after with
        | some c => some (invalid step c)
        | none =>
          if after = o.after then runSteps m after (step + 1) rest
          else some (mismatch m step o.operation after o.after)

private def compareTrace (m : Model) (t : Trace m) : Option Failure :=
  match failed m.invariants m.initial with
  | some c => some (invalid 0 c)
  | none =>
    if t.initial = m.initial then runSteps m m.initial 1 t.steps
    else some (mismatch m 0 "初期" m.initial t.initial)

-- Replay only the recorded path. All other paths and liveness belong to check.
def compareRecorded (m : Model) (t : Trace m) : Except String (Bool × Json) := do
  match compareTrace m t with
  | none => return (true, Json.mkObj [("status", "一致"), ("steps", toJson t.steps.length)])
  | some (.mismatch report) => return (false, report)
  | some (.invalid msg) => throw msg

def replay (m : Model) (src : String) : Except String (Bool × Json) := do
  compareRecorded m (← readTrace m src)

-- Integer expressions describe values relationally. A conditional picks a
-- branch by the propositional meaning of its predicate, not its Boolean result.
def Produces (s : Env) : Node .number → Int → Prop
  | .lit x, v => x = v
  | .input i, v => s[i]?.getD 0 = v
  | .add a b, v => ∃ x y, Produces s a x ∧ Produces s b y ∧ x + y = v
  | .sub a b, v => ∃ x y, Produces s a x ∧ Produces s b y ∧ x - y = v
  | .choose p a b, v =>
    (p.holds s ∧ Produces s a v) ∨ (¬p.holds s ∧ Produces s b v)

theorem produces_iff (s : Env) (e : Node .number) (v : Int) :
    Produces s e v ↔ e.eval s = v := by
  cases e with
  | lit x => simp [Produces, Node.eval]
  | input i => simp [Produces, Node.eval]
  | add a b => simp [Produces, produces_iff s a, produces_iff s b, Node.eval]
  | sub a b => simp [Produces, produces_iff s a, produces_iff s b, Node.eval]
  | choose p a b =>
    rw [Produces, produces_iff s a, produces_iff s b, Node.eval, ← Node.eval_iff s p]
    cases p.eval s <;> simp

-- Match every field exactly once, always in the same pre-state.
def Simultaneous (s : Env) : List (Node .number) → Env → Prop
  | [], [] => True
  | e :: es, v :: vs => Produces s e v ∧ Simultaneous s es vs
  | _, _ => False

theorem simultaneous_iff (s : Env) (es : List (Node .number)) (vs : Env) :
    Simultaneous s es vs ↔ es.map (·.eval s) = vs := by
  induction es generalizing vs with
  | nil => cases vs <;> simp [Simultaneous]
  | cons e es ih => cases vs <;> simp [Simultaneous, produces_iff, ih]

def Satisfies (s : Env) (conditions : List Condition) : Prop :=
  ∀ c ∈ conditions, c.tree.holds s

/-- The specification refers to the requested label and measured states alone. -/
def IsStep (m : Model) (s : Env) (label : String) (observed : Env) : Prop :=
  ∃ e ∈ edges m, e.label = label ∧ Satisfies s e.guards ∧
    Simultaneous s e.next observed ∧ Satisfies (s ++ observed) e.post ∧
    Satisfies observed m.invariants

def Follows (m : Model) : Env → List (Observation m) → Prop
  | _, [] => True
  | s, o :: rest => IsStep m s o.operation o.after ∧ Follows m o.after rest

def Conforms (m : Model) (t : Trace m) : Prop :=
  t.initial = m.initial ∧ Satisfies t.initial m.invariants ∧ Follows m t.initial t.steps

private theorem resolves_iff {m : Model} (o : Observation m) (e : Edge) :
    e ∈ edges m ∧ e.label = o.operation ↔ e = o.edge := by
  have h : e ∈ (edges m).filter (·.label == o.operation) ↔ e = o.edge := by
    rw [o.resolved, List.mem_singleton]
  simpa using h

private theorem step_iff (m : Model) (s : Env) (o : Observation m) :
    IsStep m s o.operation o.after ↔
      Satisfies s o.edge.guards ∧ o.edge.next.map (·.eval s) = o.after ∧
      Satisfies (s ++ o.after) o.edge.post ∧ Satisfies o.after m.invariants := by
  constructor
  · rintro ⟨e, he, hl, hg, hx, hp, hi⟩
    have eq := (resolves_iff o e).mp ⟨he, hl⟩
    subst e
    exact ⟨hg, (simultaneous_iff ..).mp hx, hp, hi⟩
  · rintro ⟨hg, hx, hp, hi⟩
    obtain ⟨he, hl⟩ := (resolves_iff o o.edge).mpr rfl
    exact ⟨o.edge, he, hl, hg, (simultaneous_iff ..).mpr hx, hp, hi⟩

private theorem failed_eq_none (cs : List Condition) (s : Env) :
    failed cs s = none ↔ Satisfies s cs := by
  simp [failed, List.find?_eq_none, Condition.eval, Satisfies]
  exact forall_congr' fun c => forall_congr' fun _ => Node.eval_iff s c.tree

private theorem runSteps_iff (m : Model) (s : Env) (step : Nat) (rows : List (Observation m)) :
    runSteps m s step rows = none ↔ Follows m s rows := by
  induction rows generalizing s step with
  | nil => simp [runSteps, Follows]
  | cons o rest ih =>
    rw [Follows, step_iff, runSteps]
    simp only [← failed_eq_none]
    by_cases he : o.edge.next.map (·.eval s) = o.after <;>
      simp [he] <;> repeat' split
    all_goals simp_all

private theorem compareTrace_iff (m : Model) (t : Trace m) :
    compareTrace m t = none ↔ Conforms m t := by
  unfold compareTrace Conforms
  by_cases h : t.initial = m.initial <;>
    simp [h, ← failed_eq_none] <;> split <;> simp_all [runSteps_iff]

/-- The CLI's success result is equivalent to a fully decoded measurement
    sequence satisfying the declarative transition relation. -/
theorem replay_iff (m : Model) (src : String) :
    (∃ report, replay m src = .ok (true, report)) ↔
      ∃ t, readTrace m src = .ok t ∧ Conforms m t := by
  unfold replay
  cases h : readTrace m src with
  | error msg => simp [Bind.bind, Except.bind]
  | ok t =>
    simp [Bind.bind, Except.bind, ← compareTrace_iff, compareRecorded]
    cases hx : compareTrace m t with
    | none => simp [pure, Except.pure]
    | some err => cases err <;> simp [pure, Except.pure, throw]

end J2l.Machine
