import Japanese2Lean.HttpShape

namespace J2l.Http
open Lean (Json)

/-- A rule relates one whole exchange to an independently specified source
    and destination. The schema includes both observations of persistence. -/
structure Rule where
  source : String
  label : String
  target : String
  env : Bindings
  shape : Shape

structure Contract where
  states : List String
  operations : List String
  rules : List Rule

structure Sample (c : Contract) where
  rule : Rule
  linked : rule ∈ c.rules
  data : Json

def complete (c : Contract) (table : List (Sample c)) : Bool :=
  !c.states.isEmpty && !c.operations.isEmpty &&
  decide (table.map (fun x => (x.rule.source, x.rule.label))).Nodup &&
  table.length == c.states.length * c.operations.length &&
  c.states.all fun s => c.operations.all fun op =>
    table.any fun x =>
      x.rule.source == s && x.rule.label == op && c.states.contains x.rule.target

/-- Report only the path and the kind of discrepancy, never the field value. -/
structure Failure where
  state : String
  operation : String
  error : Violation

def inspectTable {c : Contract} (table : List (Sample c)) : Option Failure :=
  table.findSome? fun x =>
    (check x.rule.shape x.rule.env x.data).map (Failure.mk x.rule.source x.rule.label)

theorem row_sound {c : Contract} {table : List (Sample c)}
    (ok : inspectTable table = none) (x : Sample c) (hx : x ∈ table) :
    Conforms x.rule.shape x.rule.env x.data := by
  rw [inspectTable, List.findSome?_eq_none_iff] at ok
  exact (check_iff ..).mp (Option.map_eq_none_iff.mp (ok x hx))

/-- A table containing an undeclared field cannot be accepted. No assumption
    about the value at that key, the other rows or array lengths is needed. -/
theorem rejects_extra_key {c : Contract} {table : List (Sample c)}
    {x : Sample c} (hx : x ∈ table) {fields obj}
    (path : Descendant x.rule.shape x.data (.object fields) (.obj obj))
    {item} (present : item ∈ obj.toList) (extra : item.1 ∉ fields.map Prod.fst) :
    inspectTable table ≠ none := by
  intro ok
  have accepted := (check_iff ..).mpr (row_sound ok x hx)
  exact extra ((nested_keys accepted path).1 item present)

theorem inspect_append_iff {c : Contract} (table observations : List (Sample c)) :
    inspectTable (table ++ observations) = none ↔
      inspectTable table = none ∧ inspectTable observations = none := by
  simp only [inspectTable, List.findSome?_eq_none_iff, List.mem_append, or_imp, forall_and]

abbrev Trace := List (String × Json)

inductive Runs {c : Contract} (table : List (Sample c)) : String → Trace → Prop
  | nil {s} : Runs table s []
  | cons {x : Sample c} {rest} (mem : x ∈ table) (tail : Runs table x.rule.target rest) :
    Runs table x.rule.source ((x.rule.label, x.data) :: rest)

/-- Semantics of the contract, independent of the observed exchanges. -/
def Allowed (c : Contract) : String → Trace → Prop
  | _, [] => True
  | s, (op, data) :: tail =>
    ∃ r ∈ c.rules, r.source = s ∧ r.label = op ∧
      Conforms r.shape r.env data ∧ Allowed c r.target tail

/-- Every finite walk in the measured graph satisfies the full contract at
    every step. This does not assume new requests repeat those observations. -/
theorem refinement {c : Contract} {table : List (Sample c)} {s : String} {path : Trace}
    (ok : inspectTable table = none) (run : Runs table s path) : Allowed c s path := by
  induction run with
  | nil => exact True.intro
  | @cons x rest mem tail ih =>
    exact ⟨x.rule, x.linked, rfl, rfl, row_sound ok x mem, ih⟩

theorem all_words {c : Contract} {table : List (Sample c)}
    (covered : complete c table = true) (ok : inspectTable table = none)
    {s : String} (hs : s ∈ c.states) (ops : List String)
    (known : ∀ op ∈ ops, op ∈ c.operations) :
    ∃ path, path.map Prod.fst = ops ∧ Runs table s path ∧ Allowed c s path := by
  induction ops generalizing s with
  | nil => exact ⟨[], rfl, .nil, True.intro⟩
  | cons op ops ih =>
    simp only [complete, Bool.and_eq_true, List.all_eq_true, List.any_eq_true,
      beq_iff_eq, List.contains_iff_mem] at covered
    obtain ⟨x, mem, ⟨src, label⟩, dst⟩ := (covered.2 s hs) op (known op (by simp))
    obtain ⟨path, eq, run, _⟩ := ih dst (fun k hk => known k (List.mem_cons_of_mem _ hk))
    subst s op
    have walk := Runs.cons mem run
    exact ⟨_, by simp [eq], walk, refinement ok walk⟩

end J2l.Http
