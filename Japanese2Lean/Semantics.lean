import Japanese2Lean.Model
namespace J2l.Node

-- Mathematical interpretation of predicates over the evaluated integer terms.
def holds (xs : Env) : Node .boolean → Prop
  | .flag i => xs[i]?.getD 0 = 1
  | .cmp op a b =>
    let l := a.eval xs
    let r := b.eval xs
    match op with
    | .ge => l ≥ r
    | .le => l ≤ r
    | .gt => l > r
    | .lt => l < r
    | .eq => l = r
    | .ne => l ≠ r
  | .both a b => holds xs a ∧ holds xs b
  | .either a b => holds xs a ∨ holds xs b
  | .implies a b => holds xs a → holds xs b
  | .neg a => ¬ holds xs a

theorem eval_iff (xs : Env) (p : Node .boolean) : p.eval xs = true ↔ p.holds xs := by
  cases p with
  | flag i => simp [eval, holds]
  | cmp op a b => cases op <;> simp [eval, holds]
  | both a b => simp [eval, holds, eval_iff xs a, eval_iff xs b]
  | either a b => simp [eval, holds, eval_iff xs a, eval_iff xs b]
  | implies a b =>
    rw [holds, ← eval_iff xs a, ← eval_iff xs b, eval]
    cases a.eval xs <;> simp
  | neg a =>
    rw [holds, ← eval_iff xs a, eval]
    simp

theorem choose_eval (xs : Env) (p : Node .boolean) (a b : Node .number) [Decidable (p.holds xs)] :
    (choose p a b).eval xs = if p.holds xs then a.eval xs else b.eval xs := by
  rw [eval]
  split
  · next h => rw [ite_eq_left ((eval_iff xs p).mp h)]
  · next h => rw [ite_eq_right (mt (eval_iff xs p).mpr h)]

end J2l.Node
