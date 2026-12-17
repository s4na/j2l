import Init

namespace J2l.Association

/-!
A request operates on singular associations with successful writes, no external
changes during the request, and append-only transactional events. Names are
opaque. A caller must justify the translation of framework calls to this AST.
-/

abbrev Flags := String → Bool

inductive Pred where
  | lit (b : Bool)
  | present (key : String)
  | neg (p : Pred)
  | both (a b : Pred)
  | either (a b : Pred)

inductive Cmd where
  | skip
  | destroy (key : String)
  | create (key : String)
  | reload
  | emit (event : String)
  | seq (a b : Cmd)
  | branch (p : Pred) (yes no : Cmd)

private def put {α : Type} (f : String → α) (key : String) (v : α) : String → α :=
  fun k => if k = key then v else f k

/- Table compiler. Instead of carrying objects or a cache, keep just the two
   observable bit vectors and the new events for this transition. -/

def Pred.eval (p : Pred) (snapshot : Flags) : Bool :=
  match p with
  | .lit b => b
  | .present k => snapshot k
  | .neg q => !(q.eval snapshot)
  | .both a b => a.eval snapshot && b.eval snapshot
  | .either a b => a.eval snapshot || b.eval snapshot

private structure Delta where
  stored : Flags
  visible : Flags
  events : List String

private def compile : Cmd → Flags → Flags → Delta
  | .skip, db, v => ⟨db, v, []⟩
  | .destroy k, db, v => ⟨put db k false, v, []⟩
  | .create k, db, v => ⟨put db k true, put v k true, []⟩
  | .reload, db, _ => ⟨db, db, []⟩
  | .emit event, db, v => ⟨db, v, [event]⟩
  | .seq a b, db, v =>
    let first := compile a db v
    let second := compile b first.stored first.visible
    {second with events := first.events ++ second.events}
  | .branch p yes no, db, v =>
    if p.eval v then compile yes db v else compile no db v

def step (cmd : Cmd) (db : Flags) (rollback : Bool) : Flags × List String :=
  if rollback then (db, []) else
    let d := compile cmd db db
    (d.stored, d.events)

/- Concrete request semantics. A missing cache entry is unloaded. Loading
   either caches a miss or stores a target. Destroying a target removes the
   persistent row but does not clear the reference held by this instance. -/

private inductive Target where
  | missing
  | live
  | destroyed

private def Target.present : Target → Bool
  | .missing => false
  | .live | .destroyed => true

private abbrev Cache := String → Option Target
private def emptyCache : Cache := fun _ => none

private def lookup (db : Flags) (cache : Cache) (k : String) : Target :=
  match cache k with
  | some t => t
  | none => if db k then .live else .missing

private def view (db : Flags) (cache : Cache) : Flags :=
  fun k => (lookup db cache k).present

-- Return the updated cache. The right operand is not loaded on a short circuit.
private def read (db : Flags) : Pred → Cache → Bool × Cache
  | .lit b, c => (b, c)
  | .present k, c =>
    let t := lookup db c k
    (t.present, put c k (some t))
  | .neg p, c =>
    let r := read db p c
    (!r.1, r.2)
  | .both a b, c =>
    let r := read db a c
    if r.1 then read db b r.2 else r
  | .either a b, c =>
    let r := read db a c
    if r.1 then r else read db b r.2

def readFresh (p : Pred) (db : Flags) := (read db p emptyCache).1

private structure Store where
  db : Flags
  cache : Cache
  events : List String

private def destroy (s : Store) (k : String) : Store :=
  match lookup s.db s.cache k with
  | .live => {s with db := put s.db k false, cache := put s.cache k (some .destroyed)}
  | t => {s with cache := put s.cache k (some t)}

private def execute : Cmd → Store → Store
  | .skip, s => s
  | .destroy k, s => destroy s k
  | .create k, s => {s with db := put s.db k true, cache := put s.cache k (some .live)}
  | .reload, s => {s with cache := emptyCache}
  | .emit e, s => {s with events := s.events ++ [e]}
  | .seq a b, s => execute b (execute a s)
  | .branch p yes no, s =>
    let r := read s.db p s.cache
    let loaded := {s with cache := r.2}
    if r.1 then execute yes loaded else execute no loaded

def request (cmd : Cmd) (db : Flags) (rollback : Bool) (past : List String) :
    Flags × List String :=
  let start : Store := ⟨db, emptyCache, past⟩
  let result := execute cmd start
  let committed := if rollback then start else result
  (committed.db, committed.events)

/-- All syntactic writes, including both arms of a conditional. -/
def Cmd.keys : Cmd → List String
  | .skip | .reload | .emit _ => []
  | .create k | .destroy k => [k]
  | .seq a b | .branch _ a b => a.keys ++ b.keys

def Cmd.writes (cmd : Cmd) (key : String) : Bool := cmd.keys.contains key

private theorem compile_frame (cmd : Cmd) (db visible : Flags) (key : String)
    (h : key ∉ cmd.keys) : (compile cmd db visible).stored key = db key := by
  induction cmd generalizing db visible with
  | skip | emit | reload => rfl
  | create k | destroy k =>
    simp [Cmd.keys] at h
    simp [compile, put, h]
  | seq a b ia ib =>
    simp [Cmd.keys] at h
    simp only [compile, ib _ _ h.2, ia _ _ h.1]
  | branch p a b ia ib =>
    simp [Cmd.keys] at h
    rw [compile]
    split
    · exact ia _ _ h.1
    · exact ib _ _ h.2

theorem step_frame (cmd : Cmd) (db : Flags) (rollback : Bool) (key : String)
    (h : cmd.writes key = false) : (step cmd db rollback).1 key = db key := by
  have h' : key ∉ cmd.keys := by simpa [Cmd.writes] using h
  cases rollback
  · exact compile_frame cmd db db key h'
  · rfl

private theorem empty_view (db : Flags) : view db emptyCache = db := by
  funext k
  cases h : db k <;> simp [view, lookup, emptyCache, h, Target.present]

private theorem same_view {db : Flags} {c d : Cache} (h : lookup db c = lookup db d) :
    view db c = view db d := by
  funext k
  exact congrArg Target.present (congrFun h k)

-- Reading may fill cache slots, but cannot change the current targets.
private theorem read_correct (p : Pred) (db : Flags) (c : Cache) :
    (read db p c).1 = p.eval (view db c) ∧
    lookup db (read db p c).2 = lookup db c := by
  induction p generalizing c with
  | lit b => exact ⟨rfl, rfl⟩
  | present k =>
    refine ⟨rfl, ?_⟩
    funext x
    by_cases h : x = k <;> simp [read, lookup, put, h]
  | neg p ih =>
    simp only [read, Pred.eval, (ih c).1, (ih c).2, and_self]
  | both a b ia ib | either a b ia ib =>
    obtain ⟨va, la⟩ := ia c
    obtain ⟨vb, lb⟩ := ib (read db a c).2
    cases ha : (read db a c).1 <;> simp [read, Pred.eval, ← va, ha, vb, lb, la, same_view la]

theorem pred_correct (p : Pred) (db : Flags) : readFresh p db = p.eval db := by
  rw [readFresh, (read_correct p db _).1, empty_view]

private def Coherent (db : Flags) (c : Cache) : Prop :=
  ∀ k, lookup db c k = .live ↔ db k = true

private theorem coherent_empty (db : Flags) : Coherent db emptyCache := by
  intro k
  cases h : db k <;> simp [lookup, emptyCache, h]

private theorem coherent_write {db : Flags} {c : Cache} (h : Coherent db c)
    (k : String) (b : Bool) (t : Target) (ok : t = .live ↔ b = true) :
    Coherent (put db k b) (put c k (some t)) := by
  intro x
  by_cases hx : x = k
  · simpa [lookup, put, hx] using ok
  · simpa [lookup, put, hx] using h x

private theorem view_write (db : Flags) (c : Cache) (k : String) (b : Bool) (t : Target) :
    view (put db k b) (put c k (some t)) = put (view db c) k t.present := by
  funext x
  by_cases hx : x = k <;> simp [view, lookup, put, hx]

private theorem put_same {α : Type} (f : String → α) (k : String) : put f k (f k) = f := by
  funext x
  by_cases hx : x = k <;> simp [put, hx]

private def retired : Target → Target
  | .missing => .missing
  | _ => .destroyed

private theorem destroy_eq (s : Store) (h : Coherent s.db s.cache) (k : String) :
    destroy s k = {s with
      db := put s.db k false
      cache := put s.cache k (some (retired (lookup s.db s.cache k)))} := by
  have absent (hne : lookup s.db s.cache k ≠ .live) : put s.db k false = s.db := by
    have hv : s.db k = false := Bool.eq_false_iff.mpr (mt (h k).mpr hne)
    rw [← hv, put_same]
  cases he : lookup s.db s.cache k with
  | live => simp [destroy, he, retired]
  | missing | destroyed =>
    have he' : lookup s.db s.cache k ≠ .live := by simp [he]
    simp [destroy, he, retired, absent he']

private def Realizes (s : Store) (past : List String) (d : Delta) : Prop :=
  s.db = d.stored ∧ view s.db s.cache = d.visible ∧
  s.events = past ++ d.events ∧ Coherent s.db s.cache

private theorem compile_correct (cmd : Cmd) (s : Store) (h : Coherent s.db s.cache) :
    Realizes (execute cmd s) s.events (compile cmd s.db (view s.db s.cache)) := by
  induction cmd generalizing s with
  | skip | emit => simp [execute, compile, Realizes, h]
  | reload => simp [execute, compile, Realizes, empty_view, coherent_empty]
  | create k =>
    have hc := coherent_write h k true .live (by simp)
    simp [execute, compile, Realizes, view_write, Target.present, hc]
  | destroy k =>
    let t := lookup s.db s.cache k
    have hc := coherent_write h k false (retired t) (by cases t <;> simp [retired])
    have hp : (retired t).present = view s.db s.cache k := by
      change (retired t).present = t.present
      cases t <;> rfl
    simp only [execute, compile, Realizes, destroy_eq s h k, view_write]
    rw [hp, put_same]
    simp [t] at hc
    simp [hc]
  | seq a b ia ib =>
    obtain ⟨ha, va, ea, ca⟩ := ia s h
    obtain ⟨hb, vb, eb, cb⟩ := ib (execute a s) ca
    rw [va, ha] at hb vb eb
    rw [ea, List.append_assoc] at eb
    exact ⟨hb, vb, eb, cb⟩
  | branch p a b ia ib =>
    obtain ⟨vp, lp⟩ := read_correct p s.db s.cache
    let loaded : Store := {s with cache := (read s.db p s.cache).2}
    have h' : Coherent loaded.db loaded.cache := by
      intro k
      rw [lp]
      exact h k
    have v' : view loaded.db loaded.cache = view s.db s.cache := same_view lp
    simp only [execute, compile, vp]
    split
    · simpa only [v'] using ia loaded h'
    · simpa only [v'] using ib loaded h'

theorem step_correct (cmd : Cmd) (db : Flags) (rollback : Bool) (past : List String) :
    request cmd db rollback past = ((step cmd db rollback).1, past ++ (step cmd db rollback).2) := by
  cases rollback with
  | true => simp [request, step]
  | false =>
    obtain ⟨d, _, e, _⟩ := compile_correct cmd ⟨db, emptyCache, past⟩ (coherent_empty db)
    simp only [empty_view] at d e
    exact Prod.ext d e

end J2l.Association
