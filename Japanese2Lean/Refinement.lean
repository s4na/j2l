import Japanese2Lean.Replay

namespace Jpl.Refinement

/-- A control fixes some fields. Each remaining field is an arbitrary
    integer counter. Row deltas are aligned with the model's field order. -/
abbrev Control := List (Option Int)

structure Row where
  source : Control
  edge : Machine.Edge
  target : Control
  delta : Env

def Matches (ctrl : Control) (s : Env) : Prop :=
  s.length = ctrl.length ∧ ∀ (i : Nat) x, ctrl[i]? = some (some x) → s[i]? = some x

def advance (r : Row) (s : Env) : Env :=
  r.target.mapIdx fun i target => target.getD (s[i]?.getD 0 + r.delta[i]?.getD 0)

private def base (ctrl : Control) : Env := ctrl.map (·.getD 0)

-- Evaluate a condition on a representative state only when every value
-- read by that condition is fixed by its control.
private def fixed (ctrl : Control) {k : Kind} : Node k → Bool
  | .lit _ => true
  | .input i | .flag i => ctrl[i]?.any Option.isSome
  | .add a b | .sub a b | .cmp _ a b | .both a b | .either a b | .implies a b =>
    fixed ctrl a && fixed ctrl b
  | .neg a => fixed ctrl a
  | .choose p a b => fixed ctrl p && fixed ctrl a && fixed ctrl b

private theorem fixed_read {ctrl : Control} {s : Env} (hs : Matches ctrl s) {i : Nat}
    (h : ctrl[i]?.any Option.isSome = true) : s[i]? = (base ctrl)[i]? := by
  obtain ⟨v, hv, hv'⟩ := (Option.any_eq_true _ _).mp h
  obtain ⟨x, rfl⟩ := Option.isSome_iff_exists.mp hv'
  simp [base, hv, hs.2 i x hv]

private theorem fixed_eval {ctrl : Control} {s : Env} (hs : Matches ctrl s)
    {k : Kind} (e : Node k) (h : fixed ctrl e = true) : e.eval s = e.eval (base ctrl) := by
  induction e with
  | lit n => rfl
  | input i | flag i => simp [Node.eval, fixed_read hs (show ctrl[i]?.any Option.isSome = true from h)]
  | neg a ih => simp [Node.eval, ih h]
  | choose p a b ip ia ib =>
    simp only [fixed, Bool.and_eq_true] at h
    simp [Node.eval, ip h.1.1, ia h.1.2, ib h.2]
  | add a b ia ib | sub a b ia ib | cmp _ a b ia ib | both a b ia ib
  | either a b ia ib | implies a b ia ib =>
    simp only [fixed, Bool.and_eq_true] at h
    simp [Node.eval, ia h.1, ib h.2]

-- Accepted arithmetic normal forms are either constants or one old counter
-- plus a constant. No choice of a counter value is used to prove a row.
private inductive Term where
  | const (v : Int)
  | counter (index : Nat) (offset : Int)
  deriving DecidableEq

private def Term.value (s : Env) : Term → Int
  | .const v => v
  | .counter i d => s[i]?.getD 0 + d

private def plus : Term → Term → Option Term
  | .const a, .const b => some (.const (a + b))
  | .const a, .counter i b | .counter i a, .const b => some (.counter i (a + b))
  | _, _ => none

private def minus : Term → Term → Option Term
  | .const a, .const b => some (.const (a - b))
  | .counter i a, .const b => some (.counter i (a - b))
  | _, _ => none

private def symbolic (ctrl : Control) : Node .number → Option Term
  | .lit x => some (.const x)
  | .input i => ctrl[i]?.map (fun x => (x.map Term.const).getD (.counter i 0))
  | .add a b => do plus (← symbolic ctrl a) (← symbolic ctrl b)
  | .sub a b => do minus (← symbolic ctrl a) (← symbolic ctrl b)
  | .choose p a b =>
    if fixed ctrl p then
      if p.eval (base ctrl) then symbolic ctrl a else symbolic ctrl b
    else none

private theorem plus_sound (s : Env) {a b t : Term} (h : plus a b = some t) :
    a.value s + b.value s = t.value s := by
  cases a <;> cases b <;> simp [plus] at h <;> subst t <;> simp [Term.value] <;> omega

private theorem minus_sound (s : Env) {a b t : Term} (h : minus a b = some t) :
    a.value s - b.value s = t.value s := by
  cases a <;> cases b <;> simp [minus] at h <;> subst t <;> simp [Term.value] <;> omega

private theorem symbolic_sound {ctrl : Control} {s : Env} (hs : Matches ctrl s)
    (e : Node .number) (t : Term) (h : symbolic ctrl e = some t) :
    e.eval s = t.value s := by
  cases e with
  | lit x =>
    simp [symbolic] at h
    subst t
    rfl
  | input i =>
    rw [symbolic] at h
    obtain ⟨x, hx, rfl⟩ := Option.map_eq_some_iff.mp h
    cases x with
    | some x => simp [Node.eval, Term.value, hs.2 i x hx]
    | none => simp [Node.eval, Term.value]
  | add a b | sub a b =>
    simp only [symbolic, Bind.bind, Option.bind_eq_some_iff] at h
    obtain ⟨x, hx, y, hy, hxy⟩ := h
    rw [Node.eval, symbolic_sound hs a x hx, symbolic_sound hs b y hy]
    first | exact plus_sound s hxy | exact minus_sound s hxy
  | choose p a b =>
    simp only [symbolic] at h
    split at h
    · next hp =>
      rw [Node.eval, fixed_eval hs p hp]
      split at h
      · next ha => rw [ite_eq_left ha]; exact symbolic_sound hs a t h
      · next hb => rw [ite_eq_right hb]; exact symbolic_sound hs b t h
    · contradiction

private def layout : Control → Control → Env → Bool
  | [], [], [] => true
  | some _ :: src, some _ :: dst, 0 :: ds
  | none :: src, none :: dst, _ :: ds => layout src dst ds
  | _, _, _ => false

private def projected (r : Row) : List Term :=
  r.target.mapIdx fun i target =>
    (target.map Term.const).getD (.counter i (r.delta[i]?.getD 0))

/-- Counter-dependent guards and other unsupported terms cannot certify a row. -/
def checkRow (r : Row) : Bool :=
  layout r.source r.target r.delta &&
  r.edge.guards.all (fun c => fixed r.source c.tree && c.eval (base r.source)) &&
  decide (r.edge.next.map (symbolic r.source) = (projected r).map some)

private theorem map_sound {ctrl : Control} {s : Env} (hs : Matches ctrl s)
    (es : List (Node .number)) (ts : List Term)
    (h : es.map (symbolic ctrl) = ts.map some) :
    es.map (·.eval s) = ts.map (Term.value s) := by
  induction es generalizing ts with
  | nil => cases ts <;> simp_all
  | cons e es ih =>
    cases ts with
    | nil => contradiction
    | cons t ts =>
      simp only [List.map_cons, List.cons.injEq] at h
      simp only [List.map_cons, symbolic_sound hs e t h.1, ih ts h.2]

private theorem projected_eq (r : Row) (s : Env) :
    (projected r).map (Term.value s) = advance r s := by
  apply List.ext_getElem?
  intro i
  simp only [List.getElem?_map, projected, advance, List.getElem?_mapIdx]
  cases r.target[i]? with
  | none => rfl
  | some c => cases c <;> rfl

theorem matches_advance (r : Row) (s : Env) : Matches r.target (advance r s) := by
  constructor
  · simp [advance]
  · intro i x h
    simp [advance, List.getElem?_mapIdx, h]

/-- No bound or invariant is required for the incoming integer counters. -/
theorem checkRow_sound (r : Row) (s : Env) (ok : checkRow r = true) (hs : Matches r.source s) :
    Machine.Satisfies s r.edge.guards ∧
    r.edge.next.map (·.eval s) = advance r s ∧ Matches r.target (advance r s) := by
  simp only [checkRow, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at ok
  refine ⟨?_, (map_sound hs _ _ ok.2).trans (projected_eq r s), matches_advance r s⟩
  intro c hc
  obtain ⟨hc₁, hc₂⟩ := ok.1.2 c hc
  rw [← Node.eval_iff, fixed_eval hs c.tree hc₁]
  exact hc₂

/-- A certificate links a concrete transition to an actual edge of the model.
    Both names matter, even if two states have identical observable fields. -/
structure Link (m : Machine.Model) where
  src : String
  dst : String
  row : Row
  linked : row.edge ∈ Machine.edges m

private def validLink {m : Machine.Model} (states : List (String × Control))
    (l : Link m) : Bool :=
  states.contains (l.src, l.row.source) &&
  states.contains (l.dst, l.row.target) && checkRow l.row

/-- Validate the entire named graph, including transitions not reached by a
    particular test. A zero-counter initial state is supplied separately. -/
def certify (m : Machine.Model) (states : List (String × Control)) (links : List (Link m)) : Bool :=
  !states.isEmpty && decide (links.map fun l => (l.src, l.row.edge.label)).Nodup &&
  links.all (validLink states) &&
  states.all fun pair =>
    (states.filter (·.1 == pair.1) == [pair]) &&
    (Machine.edges m).all fun e =>
      links.any fun l => l.src == pair.1 && l.row.edge.label == e.label

private theorem link_ok {m : Machine.Model} {states : List (String × Control)}
    {links : List (Link m)} (ok : certify m states links = true)
    {l : Link m} (mem : l ∈ links) :
    ((l.src, l.row.source) ∈ states ∧ (l.dst, l.row.target) ∈ states) ∧
      checkRow l.row = true := by
  simp only [certify, Bool.and_eq_true, List.all_eq_true, validLink, List.contains_iff_mem] at ok
  exact ok.1.2 l mem

private theorem unique_control {m : Machine.Model} {states : List (String × Control)}
    {links : List (Link m)} (ok : certify m states links = true)
    {name : String} {a b : Control} (ha : (name, a) ∈ states) (hb : (name, b) ∈ states) :
    a = b := by
  simp only [certify, Bool.and_eq_true, List.all_eq_true, beq_iff_eq] at ok
  have unique : states.filter (·.1 == name) = [(name, b)] := (ok.2 _ hb).1
  have member : (name, a) ∈ states.filter (·.1 == name) := List.mem_filter.mpr ⟨ha, by simp⟩
  simpa [unique] using member

/-- Successive links must meet at the exact same named state. -/
inductive Runs {m : Machine.Model} (links : List (Link m)) :
    String → Env → List (String × Env) → Prop
  | nil {name s} : Runs links name s []
  | cons {l : Link m} {s rest} (mem : l ∈ links)
      (tail : Runs links l.dst (advance l.row s) rest) :
      Runs links l.src s ((l.row.edge.label, advance l.row s) :: rest)

/-- The observable step relation of the model. As in the generated Reach
    relation, invariants and postconditions are separate proof obligations. -/
def ModelRun (m : Machine.Model) : Env → List (String × Env) → Prop
  | _, [] => True
  | s, (label, after) :: rest =>
    (∃ e ∈ Machine.edges m, e.label = label ∧ Machine.Satisfies s e.guards ∧
      Machine.Simultaneous s e.next after) ∧ ModelRun m after rest

/-- For every finite run, preserve labels and all intermediate observations
    regardless of starting counter values. -/
theorem simulation {m : Machine.Model} {states : List (String × Control)}
    {links : List (Link m)} (ok : certify m states links = true)
    {name : String} {ctrl : Control} {s : Env} {path : List (String × Env)}
    (run : Runs links name s path) (hc : (name, ctrl) ∈ states) (hs : Matches ctrl s) :
    ModelRun m s path := by
  induction run generalizing ctrl with
  | nil => exact True.intro
  | @cons l s rest mem tail ih =>
    obtain ⟨⟨src, dst⟩, checked⟩ := link_ok ok mem
    have eq := unique_control ok hc src
    subst ctrl
    obtain ⟨guards, next, target⟩ := checkRow_sound l.row s checked hs
    exact ⟨⟨l.row.edge, l.linked, rfl, guards, (Machine.simultaneous_iff ..).mpr next⟩,
      ih dst target⟩

private theorem has_run {m : Machine.Model} {states : List (String × Control)}
    {links : List (Link m)} (ok : certify m states links = true)
    (name : String) (ctrl : Control) (hc : (name, ctrl) ∈ states) (s : Env)
    (ops : List String) (known : ∀ op ∈ ops, op ∈ (Machine.edges m).map (·.label)) :
    ∃ path, path.map Prod.fst = ops ∧ Runs links name s path := by
  induction ops generalizing name ctrl s with
  | nil => exact ⟨[], rfl, .nil⟩
  | cons op ops ih =>
    obtain ⟨e, he, rfl⟩ := List.mem_map.mp (known op (by simp))
    have coverage := ok
    simp only [certify, Bool.and_eq_true, List.all_eq_true, List.any_eq_true, beq_iff_eq] at coverage
    obtain ⟨l, mem, src, label⟩ := (coverage.2 _ hc).2 e he
    obtain ⟨path, eq, run⟩ := ih l.dst l.row.target (link_ok ok mem).1.2 (advance l.row s)
      (fun label h => known label (List.mem_cons_of_mem _ h))
    change l.src = name at src
    subst name
    exact ⟨(_, _) :: path, by simp [eq, label], .cons mem run⟩

private theorem initial_matches {ctrl : Control} {s : Env} (h : ctrl.map (·.getD 0) = s) :
    Matches ctrl s := by
  subst s
  constructor
  · simp
  · intro i x hx
    simp [hx]

/-- Certification gives a matching run for every finite command sequence
    starting at any named initial state. No depth bound is used. -/
theorem all_words (m : Machine.Model) (states : List (String × Control)) (links : List (Link m))
    (ok : certify m states links = true)
    (name : String) (ctrl : Control) (hc : (name, ctrl) ∈ states)
    (initial : ctrl.map (·.getD 0) = m.initial)
    (ops : List String) (known : ∀ op ∈ ops, op ∈ (Machine.edges m).map (·.label)) :
    ∃ path, path.map Prod.fst = ops ∧ Runs links name m.initial path ∧ ModelRun m m.initial path := by
  obtain ⟨path, labels, run⟩ := has_run ok name ctrl hc m.initial ops known
  exact ⟨path, labels, run, simulation ok run hc (initial_matches initial)⟩

end Jpl.Refinement
