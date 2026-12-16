namespace Jpl

structure Input where
  name : String
  lower : Option Int
  unit : String

-- Linear expressions are lists of signed terms. Operations are expanded during parsing.
inductive Term where
  | lit (value : Int)
  | input (index : Nat) (name : String) (unit : String)

abbrev Expr := List (Bool × Term)
abbrev Env := List Int

def Expr.eval (e : Expr) (xs : Env) : Int :=
  e.foldl (fun n (plus, t) =>
    let v := match t with
      | .lit k => k
      | .input i .. => xs[i]?.getD 0
    if plus then n + v else n - v) 0

inductive Op where
  | ge | le | gt | lt | eq | ne

structure Condition where
  line : Nat
  source : String
  lhs : Expr
  op : Op
  rhs : Expr

def Condition.eval (c : Condition) (xs : Env) : Bool :=
  let a := Expr.eval c.lhs xs
  let b := Expr.eval c.rhs xs
  match c.op with
  | .ge => decide (a ≥ b)
  | .le => decide (a ≤ b)
  | .gt => decide (a > b)
  | .lt => decide (a < b)
  | .eq => a == b
  | .ne => a != b

structure Spec where
  title : String
  inputs : List Input := []
  assumptions : List Condition := []
  actions : List (String × Expr × String) := []
  claims : List Condition := []

def Spec.accepts (s : Spec) (xs : Env) : Bool :=
  xs.length == s.inputs.length &&
  (s.inputs.zip xs).all (fun (i, x) => i.lower.all (· ≤ x)) &&
  s.assumptions.all (·.eval xs)

end Jpl
