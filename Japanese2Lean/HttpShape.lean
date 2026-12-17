import Lean.Data.Json

namespace J2l.Http
open Lean (Json)

abbrev Bindings := List (String × Json)

inductive Atom where
  | string | number | integer | boolean | null
  | const (v : Json)
  | ref (name : String)

/-- In an object entry the Boolean is true for a required field. -/
inductive Shape where
  | atom (a : Atom)
  | nullable (s : Shape)
  | array (s : Shape)
  | object (fields : List (String × Bool × Shape))

abbrev Field := String × Bool × Shape

structure Violation where
  path : List String
  reason : String

private theorem field_lt {fields : List Field} {f : Field} (h : f ∈ fields) :
    sizeOf f.2.2 < sizeOf (Shape.object fields) := by
  have hf := List.sizeOf_lt_of_mem h
  obtain ⟨name, required, shape⟩ := f
  simp only [Shape.object.sizeOf_spec, Prod.mk.sizeOf_spec] at *
  omega

def Shape.refs : Shape → List String
  | .atom (.ref name) => [name]
  | .atom _ => []
  | .nullable s | .array s => s.refs
  | .object fields => fields.attach.flatMap fun f => f.val.2.2.refs
termination_by s => sizeOf s
decreasing_by
  all_goals first | exact field_lt f.property | simp_wf

private def primitive : Json → Bool
  | .arr _ | .obj _ => false
  | _ => true

-- Only designated schema constructors are accepted. JSON duplicate keys are
-- rejected by the wire decoder before this function receives the object.
private def parseAt : Nat → Json → Except String Shape
  | 0, _ => .error "応答形式の入れ子が深すぎます"
  | n+1, data => do
    let invalid := "応答形式の項目または型を確認してください"
    match data with
    | .str "string" => return .atom .string
    | .str "number" => return .atom .number
    | .str "integer" => return .atom .integer
    | .str "boolean" => return .atom .boolean
    | .str "null" => return .atom .null
    | .obj obj =>
      match obj.toList with
      | [("const", v)] =>
        unless primitive v do throw "const には単一の値を指定してください"
        return .atom (.const v)
      | [("ref", .str name)] =>
        if name.trimAscii.isEmpty then throw "ref には参照名を指定してください"
        return .atom (.ref name)
      | [("array", child)] => return .array (← parseAt n child)
      | [("nullable", child)] => return .nullable (← parseAt n child)
      | _ =>
        unless obj.contains "object" && obj.size == (if obj.contains "optional" then 2 else 1) do
          throw invalid
        let required ← (← data.getObjVal? "object").getObj?
        let optional ← match obj.get? "optional" with
          | none => pure []
          | some o => do pure (← o.getObj?).toList
        if optional.any (fun (k, _) => required.contains k) then
          throw "同じ項目を必須と任意の両方に指定できません"
        let fields ← required.toList.mapM fun (k, v) => do pure (k, true, ← parseAt n v)
        let extra ← optional.mapM fun (k, v) => do pure (k, false, ← parseAt n v)
        return .object (fields ++ extra)
    | _ => throw invalid

def parseShape (data : Json) : Except String Shape := parseAt 128 data

-- Restrict constants and bindings to scalars. A reference can never
-- smuggle an open object or an array around the recursive checks.
private def same : Json → Json → Bool
  | .null, .null => true
  | .num x, .num y => decide (x = y)
  | .bool x, .bool y => x == y
  | .str x, .str y => x == y
  | _, _ => false

private def issue (reason : String) : Option Violation := some ⟨[], reason⟩

private def checkAtom (a : Atom) (env : Bindings) (v : Json) : Option Violation :=
  match a, v with
  | .string, .str _ | .number, .num _ | .integer, .num ⟨_, 0⟩
  | .boolean, .bool _ | .null, .null => none
  | .const x, _ => if same x v then none else issue "value"
  | .ref key, _ =>
    match env.lookup key with
    | none => issue "unbound"
    | some x => if same x v then none else issue "value"
  | _, _ => issue "type"

def Accepts (a : Atom) (env : Bindings) (v : Json) : Prop :=
  match a with
  | .string => ∃ x, v = .str x
  | .number => ∃ x, v = .num x
  | .integer => ∃ n, v = .num ⟨n, 0⟩
  | .boolean => ∃ x, v = .bool x
  | .null => v = .null
  | .const x => primitive v = true ∧ x = v
  | .ref key => primitive v = true ∧ env.lookup key = some v

private theorem same_iff (x y : Json) : same x y = true ↔ primitive y = true ∧ x = y := by
  cases x <;> cases y <;> simp [same, primitive]

private theorem atom_iff (a : Atom) (env : Bindings) (v : Json) :
    checkAtom a env v = none ↔ Accepts a env v := by
  cases a with
  | const x => simp [checkAtom, issue, Accepts, same_iff]
  | ref key =>
    cases h : env.lookup key <;> simp [checkAtom, issue, Accepts, h, same_iff]
  | integer =>
    cases v with
    | num n => obtain ⟨n, e⟩ := n; cases e <;> simp [checkAtom, Accepts, issue]
    | _ => simp [checkAtom, Accepts, issue]
  | _ => cases v <;> simp [checkAtom, Accepts, issue]

private def under (part : String) (err : Option Violation) : Option Violation :=
  err.map fun e => { e with path := part :: e.path }

private def unexpected (fields : List Field) (data : Bindings) : Option Violation :=
  let names := fields.map Prod.fst
  (data.find? fun kv => !names.contains kv.1).map fun kv => ⟨[kv.1], "unexpected_key"⟩

def check (s : Shape) (env : Bindings) (data : Json) : Option Violation :=
  match s with
  | .atom a => checkAtom a env data
  | .nullable child => if data.isNull then none else check child env data
  | .array child =>
    match data with
    | .arr xs => xs.toList.zipIdx.findSome? fun (v, i) => under (toString i) (check child env v)
    | _ => issue "type"
  | .object fields =>
    match data with
    | .obj obj =>
      match unexpected fields obj.toList with
      | some e => some e
      | none =>
        fields.attach.findSome? fun f =>
          under f.val.1 <| match obj.get? f.val.1 with
          | none => if f.val.2.1 then issue "missing_key" else none
          | some v => check f.val.2.2 env v
    | _ => issue "type"
termination_by sizeOf s
decreasing_by
  all_goals first | exact field_lt f.property | simp_wf

/-- Objects have a closed set of allowed names. A missing field must be
    optional. A present field must conform regardless of optionality. -/
def Conforms (s : Shape) (env : Bindings) (data : Json) : Prop :=
  match s with
  | .atom a => Accepts a env data
  | .nullable child => data = .null ∨ Conforms child env data
  | .array child =>
    match data with
    | .arr xs => ∀ x ∈ xs.toList, Conforms child env x
    | _ => False
  | .object fields =>
    match data with
    | .obj obj =>
      (∀ item ∈ obj.toList, item.1 ∈ fields.map Prod.fst) ∧
      ∀ f ∈ fields, match obj.get? f.1 with
        | none => f.2.1 = false
        | some v => Conforms f.2.2 env v
    | _ => False
termination_by sizeOf s
decreasing_by
  all_goals first | apply field_lt; assumption | simp_wf

private theorem unexpected_iff (fields : List Field) (rows : Bindings) :
    unexpected fields rows = none ↔ ∀ item ∈ rows, item.1 ∈ fields.map Prod.fst := by
  simp only [unexpected, Option.map_eq_none_iff, List.find?_eq_none, Bool.not_eq_true',
    Bool.not_eq_false, List.contains_iff_mem]

private theorem atIndex_iff (l : List Json) (p : Json → Prop) :
    (∀ item ∈ l.zipIdx, p item.1) ↔ ∀ x ∈ l, p x := by
  have h : (∀ x ∈ (l.zipIdx.map Prod.fst), p x) ↔ ∀ x ∈ l, p x := by
    rw [List.zipIdx_map_fst]
  simpa only [List.forall_mem_map] using h

private theorem isNull_iff (data : Json) : data.isNull = true ↔ data = .null := by
  cases data <;> simp [Json.isNull]

theorem check_iff (s : Shape) (env : Bindings) (data : Json) :
    check s env data = none ↔ Conforms s env data := by
  cases s with
  | atom a => rw [check, Conforms, atom_iff]
  | nullable child =>
    rw [check, Conforms]
    by_cases h : data = .null
    · simp [h, Json.isNull]
    · simp [isNull_iff, h, check_iff child env data]
  | array child =>
    cases data with
    | arr xs =>
      rw [check, Conforms, List.findSome?_eq_none_iff]
      simp only [under, Option.map_eq_none_iff, check_iff child env]
      exact atIndex_iff _ (Conforms child env)
    | _ => simp [check, Conforms, issue]
  | object fields =>
    cases data with
    | obj obj =>
      rw [check, Conforms]
      cases h : unexpected fields obj.toList with
      | some e =>
        have no := mt (unexpected_iff fields obj.toList).mpr (show unexpected fields obj.toList ≠ none by simp [h])
        exact ⟨(fun h' => nomatch h'), fun valid => (no valid.1).elim⟩
      | none =>
        have ok := (unexpected_iff fields obj.toList).mp h
        simp only [List.findSome?_eq_none_iff, under, Option.map_eq_none_iff]
        constructor
        · intro found
          refine ⟨ok, ?_⟩
          intro f hf
          have hf' := found ⟨f, hf⟩ (List.mem_attach ..)
          cases key : obj.get? f.1 with
          | none => simpa [key, issue] using hf'
          | some x => exact (check_iff f.2.2 env x).mp (by simpa [key] using hf')
        · intro valid f _
          have hf' := valid.2 f.val f.property
          cases key : obj.get? f.val.1 with
          | none => simpa [key, issue] using hf'
          | some x => exact (check_iff f.val.2.2 env x).mpr (by simpa [key] using hf')
    | _ => simp [check, Conforms, issue]
termination_by sizeOf s
decreasing_by
  all_goals first | exact field_lt f.property | apply field_lt; assumption | simp_wf

/-- A path through a schema and a response. This includes optional fields
    when present, every array position, and non-null values under nullable. -/
inductive Descendant : Shape → Json → Shape → Json → Prop where
  | here {s data} : Descendant s data s data
  | nullable {child value s data} (present : value ≠ Json.null)
      (tail : Descendant child value s data) :
      Descendant (.nullable child) value s data
  | element {child values value s data} (mem : value ∈ values.toList)
      (tail : Descendant child value s data) :
      Descendant (.array child) (.arr values) s data
  | field {fields obj} {f : Field} {value s data} (declared : f ∈ fields)
      (present : obj.get? f.1 = some value) (tail : Descendant f.2.2 value s data) :
      Descendant (.object fields) (.obj obj) s data

theorem Descendant.conforms {root response s data env}
    (path : Descendant root response s data) (ok : Conforms root env response) :
    Conforms s env data := by
  induction path with
  | here => exact ok
  | nullable present _ ih =>
    rw [Conforms] at ok
    exact ih (ok.resolve_left present)
  | element mem _ ih =>
    rw [Conforms] at ok
    exact ih (ok _ mem)
  | field declared present _ ih =>
    rw [Conforms] at ok
    have nested := ok.2 _ declared
    rw [present] at nested
    exact ih nested

/-- For every object reached in an accepted response, all returned keys
    are declared and every required field is present and correctly typed. -/
theorem nested_keys {root response env fields obj}
    (ok : check root env response = none)
    (path : Descendant root response (.object fields) (.obj obj)) :
    (∀ item ∈ obj.toList, item.1 ∈ fields.map Prod.fst) ∧
    ∀ f ∈ fields, f.2.1 = true →
      ∃ value, obj.get? f.1 = some value ∧ Conforms f.2.2 env value := by
  have valid := path.conforms ((check_iff ..).mp ok)
  rw [Conforms] at valid
  refine ⟨valid.1, ?_⟩
  intro f hf required
  have child := valid.2 f hf
  cases present : obj.get? f.1 with
  | none => simp [present, required] at child
  | some v => exact ⟨v, rfl, by simpa [present] using child⟩

end J2l.Http
