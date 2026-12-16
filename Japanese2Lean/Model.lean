namespace Jpl

structure Input where
  name : String
  lower : Option Int
  unit : String
  flag : Bool := false

-- Boolean inputs use 0 and 1 in both search rows and linear arithmetic proofs.
def Input.accepts (x : Input) (v : Int) : Bool :=
  if x.flag then v == 0 || v == 1 else x.lower.all (· ≤ v)

def Input.display (x : Input) (v : Int) : String :=
  if x.flag then (if v == 1 then "真" else "偽") else s!"{v}{x.unit}"

abbrev Env := List Int

inductive Op where
  | ge | le | gt | lt | eq | ne

-- The result index prevents arithmetic on predicates and non-boolean guards.
inductive Kind where
  | number | boolean

abbrev Kind.value : Kind → Type
  | .number => Int
  | .boolean => Bool

inductive Node : Kind → Type where
  | lit (n : Int) : Node .number
  | input (i : Nat) : Node .number
  | flag (i : Nat) : Node .boolean
  | add (a b : Node .number) : Node .number
  | sub (a b : Node .number) : Node .number
  | cmp (op : Op) (a b : Node .number) : Node .boolean
  | both (a b : Node .boolean) : Node .boolean
  | either (a b : Node .boolean) : Node .boolean
  | implies (a b : Node .boolean) : Node .boolean
  | neg (a : Node .boolean) : Node .boolean
  | choose (p : Node .boolean) (a b : Node .number) : Node .number

def Node.eval {α : Kind} (xs : Env) : Node α → α.value
  | .lit n => n
  | .input i => xs[i]?.getD 0
  | .flag i => xs[i]?.getD 0 == 1
  | .add a b => eval xs a + eval xs b
  | .sub a b => eval xs a - eval xs b
  | .cmp op a b =>
    let l := eval xs a
    let r := eval xs b
    match op with
    | .ge => decide (l ≥ r)
    | .le => decide (l ≤ r)
    | .gt => decide (l > r)
    | .lt => decide (l < r)
    | .eq => l == r
    | .ne => l != r
  | .both a b => eval xs a && eval xs b
  | .either a b => eval xs a || eval xs b
  | .implies a b => !eval xs a || eval xs b
  | .neg a => !eval xs a
  | .choose p a b => if eval xs p = true then eval xs a else eval xs b

def Node.literals {α : Kind} : Node α → List Int
  | .lit n => [n]
  | .input _ | .flag _ => []
  | .add a b | .sub a b | .cmp _ a b => literals a ++ literals b
  | .both a b | .either a b | .implies a b => literals a ++ literals b
  | .neg a => literals a
  | .choose p a b => literals p ++ literals a ++ literals b

def Node.terms {α : Kind} : Node α → Nat
  | .lit _ | .input _ | .flag _ => 1
  | .add a b | .sub a b | .cmp _ a b => terms a + terms b
  | .both a b | .either a b | .implies a b => terms a + terms b
  | .neg a => terms a
  | .choose p a b => terms p + terms a + terms b

structure Expr where
  tree : Node .number
  unit : Option String
  terms : Nat

def Expr.eval (e : Expr) (xs : Env) := e.tree.eval xs

structure Condition where
  line : Nat
  source : String
  tree : Node .boolean

def Condition.eval (c : Condition) (xs : Env) := c.tree.eval xs

structure Spec where
  title : String
  inputs : List Input := []
  assumptions : List Condition := []
  actions : List (String × Expr × String) := []
  claims : List Condition := []

def Spec.accepts (s : Spec) (xs : Env) : Bool :=
  xs.length == s.inputs.length &&
  (s.inputs.zip xs).all (fun (i, x) => i.accepts x) &&
  s.assumptions.all (·.eval xs)

end Jpl
