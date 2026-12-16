import Japanese2Lean.Association

namespace Jpl.Association

/-- A request starts with a fresh object. Its label includes the outcome
    (commit or rollback). Fields are read on a separate, fresh object. -/
structure Action where
  label : String
  body : Cmd
  rollback : Bool

structure Program where
  actions : List Action
  fields : List Pred
  -- A named event counter or, for none, the total number of events.
  counters : List (Option String)

structure Control where
  name : String
  present : List String
  view : List Bool
  deriving DecidableEq

def Control.db (c : Control) : Flags := c.present.contains

structure Row where
  source : String
  label : String
  target : String
  delta : List Nat

structure Table where
  states : List Control
  rows : List Row

def Table.next (t : Table) (s : Control) (label : String) : Option (Control × List Nat) := do
  let row ← t.rows.find? (fun r => r.source == s.name && r.label == label)
  let dst ← t.states.find? (·.name == row.target)
  return (dst, row.delta)

private def count (events : List String) : Option String → Nat
  | none => events.length
  | some name => events.count name

def counts (p : Program) (events : List String) : List Nat :=
  p.counters.map (count events)

private theorem counts_append (p : Program) (xs ys : List String) :
    counts p (xs ++ ys) = List.zipWith (· + ·) (counts p xs) (counts p ys) := by
  unfold counts
  induction p.counters with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.map_cons, List.zipWith_cons_cons, ih]
    cases c <;> simp [count]

-- Include hidden associations as well as fields visible to the specification.
-- In particular, states with the same JSON projection are not interchangeable.
private def checkAction (p : Program) (t : Table) (s : Control) (a : Action) : Bool :=
  match t.next s a.label with
  | none => false
  | some (dst, delta) =>
    let result := step a.body s.db a.rollback
    (s.present ++ dst.present ++ a.body.keys).all (fun k => result.1 k == dst.db k) &&
      delta == counts p result.2

/-- Require exactly one row per state and action. No coverage or reachability
    assumption is inferred from the paths executed by an application test. -/
def checkTable (p : Program) (t : Table) : Bool :=
  !t.states.isEmpty && !p.actions.isEmpty &&
  decide (t.states.map (·.name)).Nodup &&
  decide (p.actions.map (·.label)).Nodup &&
  decide (t.rows.map (fun r => (r.source, r.label))).Nodup &&
  t.rows.length == t.states.length * p.actions.length &&
  t.states.all fun s =>
    s.view == p.fields.map (·.eval s.db) && p.actions.all (checkAction p t s)

private theorem checks {p : Program} {t : Table} (ok : checkTable p t = true)
    {s : Control} (hs : s ∈ t.states) :
    s.view = p.fields.map (·.eval s.db) ∧ ∀ a ∈ p.actions, checkAction p t s a = true := by
  simp only [checkTable, Bool.and_eq_true, List.all_eq_true, beq_iff_eq] at ok
  exact ok.2 s hs

private theorem next_mem {t : Table} {s dst : Control} {name : String} {ds : List Nat}
    (h : t.next s name = some (dst, ds)) : dst ∈ t.states := by
  simp only [Table.next, Bind.bind, Option.bind_eq_some_iff, pure,
    Option.some.injEq, Prod.mk.injEq] at h
  obtain ⟨_, _, target, found, rfl, _⟩ := h
  exact List.mem_of_find?_eq_some found

private theorem equal_db (s dst : Control) (a : Action)
    (h : (s.present ++ dst.present ++ a.body.keys).all
      (fun k => (step a.body s.db a.rollback).1 k == dst.db k) = true) :
    (step a.body s.db a.rollback).1 = dst.db := by
  funext k
  by_cases known : k ∈ s.present ++ dst.present ++ a.body.keys
  · exact beq_iff_eq.mp (List.all_eq_true.mp h k known)
  · simp only [List.mem_append, not_or] at known
    have hw : a.body.writes k = false := by simp [Cmd.writes, known.2]
    rw [step_frame _ _ _ _ hw]
    simp [Control.db, known.1.1, known.1.2]

/-- Every checked action, on any prior history, agrees on the full persisted
    state and on every event counter. The application may load and destroy
    associated objects before it reaches its final decision. -/
theorem action_correct {p : Program} {t : Table} (ok : checkTable p t = true)
    {s : Control} (hs : s ∈ t.states) {a : Action} (ha : a ∈ p.actions) (past : List String) :
    ∃ dst ds, t.next s a.label = some (dst, ds) ∧ dst ∈ t.states ∧
      (request a.body s.db a.rollback past).1 = dst.db ∧
      counts p (request a.body s.db a.rollback past).2 =
        List.zipWith (· + ·) (counts p past) ds := by
  have check := (checks ok hs).2 a ha
  unfold checkAction at check
  cases h : t.next s a.label with
  | none => simp [h] at check
  | some pair =>
    obtain ⟨dst, ds⟩ := pair
    simp only [h, Bool.and_eq_true, beq_iff_eq] at check
    refine ⟨dst, ds, rfl, next_mem h, ?_, ?_⟩
    · rw [step_correct]
      exact equal_db s dst a check.1
    · rw [step_correct, check.2, counts_append]

abbrev Snapshot := List Bool × List Nat

/-- Direct execution reads the DB and the actual event log afresh at every
    request boundary, including the initial state. -/
def execute (p : Program) (db : Flags) (past : List String) : List Action → List Snapshot
  | [] => [(p.fields.map (fun pred => readFresh pred db), counts p past)]
  | a :: tail =>
    let after := request a.body db a.rollback past
    (p.fields.map (fun pred => readFresh pred db), counts p past) ::
      execute p after.1 after.2 tail

/-- Table execution sees only state names, stored field values and deltas. -/
def play (t : Table) (s : Control) (totals : List Nat) : List String → Option (List Snapshot)
  | [] => some [(s.view, totals)]
  | label :: tail => do
    let (dst, ds) ← t.next s label
    return (s.view, totals) :: (← play t dst (List.zipWith (· + ·) totals ds) tail)

/-- For every finite sequence, the table gives all the same observations as
    running the decoded program with a lazy association cache. -/
theorem table_correct {p : Program} {t : Table} (ok : checkTable p t = true)
    {s : Control} (hs : s ∈ t.states) (past : List String) (ops : List Action)
    (known : ∀ a ∈ ops, a ∈ p.actions) :
    play t s (counts p past) (ops.map (·.label)) = some (execute p s.db past ops) := by
  induction ops generalizing s past with
  | nil => simp [play, execute, (checks ok hs).1, pred_correct]
  | cons a tail ih =>
    obtain ⟨dst, ds, next, mem, db, events⟩ := action_correct ok hs (known a (by simp)) past
    have rest := ih mem (request a.body s.db a.rollback past).2
      (fun op h => known op (List.mem_cons_of_mem _ h))
    rw [events] at rest
    simp [play, execute, next, db, rest, (checks ok hs).1, pred_correct]

end Jpl.Association
