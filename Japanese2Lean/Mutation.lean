import Std.Data.HashSet
import Japanese2Lean.Verifier

namespace J2l.Mutation

private abbrev NumExpr := Node .number

private def boundary : Op → Op
  | .ge => .gt
  | .gt => .ge
  | .le => .lt
  | .lt => .le
  | .eq => .ne
  | .ne => .eq

-- Only mutate one site at a time. Earlier operations are opaque leaves here.
private def edits (inputs : List Input) {k : Kind} : Node k → List (Node k)
  | .lit n => [.lit (n - 1), .lit (n + 1), .lit 0]
  | .input i =>
    let origin := inputs[i]?
    let others := inputs.zipIdx.filterMap fun (x, j) =>
      if !x.flag && origin.any (·.unit == x.unit) && i != j then
        some (Node.input j)
      else none
    .lit 0 :: others
  | .flag i =>
    .neg (.flag i) :: inputs.zipIdx.filterMap fun (x, j) =>
      if x.flag && i != j then some (Node.flag j) else none
  | .add a b => [.sub a b, a, b] ++ (edits inputs a).map (.add · b) ++ (edits inputs b).map (.add a ·)
  | .sub a b => [.add a b, a, b] ++ (edits inputs a).map (.sub · b) ++ (edits inputs b).map (.sub a ·)
  | .cmp op a b => [.cmp (boundary op) a b] ++
      (edits inputs a).map (.cmp op · b) ++ (edits inputs b).map (.cmp op a ·)
  | .both a b => [.either a b, a, b] ++
      (edits inputs a).map (.both · b) ++ (edits inputs b).map (.both a ·)
  | .either a b => [.both a b, a, b] ++
      (edits inputs a).map (.either · b) ++ (edits inputs b).map (.either a ·)
  | .implies a b => [.both a b, b] ++
      (edits inputs a).map (.implies · b) ++ (edits inputs b).map (.implies a ·)
  | .neg a => a :: (edits inputs a).map Node.neg
  | .choose p a b => [.choose p b a, a, b] ++ (edits inputs p).map (.choose · a b) ++
      (edits inputs a).map (.choose p · b) ++ (edits inputs b).map (.choose p a ·)

-- The parser normally inlines prior operations. Give them temporary indices
-- while editing, then substitute their original definitions before verification.
private def expand (s : Spec) {k : Kind} : Node k → Node k
  | .lit n => .lit n
  | .input i =>
    if i < s.inputs.length then .input i
    else (s.actions[i - s.inputs.length]?.map (·.2.1.tree)).getD (.input i)
  | .flag i => .flag i
  | .add a b => .add (expand s a) (expand s b)
  | .sub a b => .sub (expand s a) (expand s b)
  | .cmp op a b => .cmp op (expand s a) (expand s b)
  | .both a b => .both (expand s a) (expand s b)
  | .either a b => .either (expand s a) (expand s b)
  | .implies a b => .implies (expand s a) (expand s b)
  | .neg a => .neg (expand s a)
  | .choose p a b => .choose (expand s p) (expand s a) (expand s b)

private def rhs (src : String) : String :=
  (String.intercalate " = " ((src.splitOn " = ").drop 1)).trimAscii.toString

-- Reparse later actions and all claims using the changed binding. Never
-- substitute by structural equality: unrelated definitions can be identical.
private def rebuild (s : Spec) (idx : Nat) (tree : NumExpr) : Except String Spec := do
  let mut changed := {s with actions := s.actions.take idx}
  for (name, e, src) in s.actions.drop idx do
    let value ← if changed.actions.length == idx then
        pure {e with tree, terms := tree.terms}
      else operation changed (rhs src)
    changed := {changed with actions := changed.actions ++ [(name, value, src)]}
  let claims ← s.claims.mapM fun c => condition changed c.line c.source
  return {changed with claims}

private inductive Outcome where
  | killed (line : Nat) (xs : Env)
  | survived (xs : Env)
  | equivalent
  | unknown

private def classify (s changed : Spec) (baseline : List Env) (before after : NumExpr) : IO Outcome := do
  -- Replacing a literal can remove it from the new sample seeds. Both sets
  -- satisfy the same preconditions, so retain the original boundaries too.
  let rows := baseline ++ (samples changed).filter changed.accepts
  for c in changed.claims do
    if let some xs := rows.find? (fun xs => !c.eval xs) then
      return .killed c.line xs
  let some xs := rows.find? (fun xs => before.eval xs != after.eval xs) | do
    let same : Condition := ⟨0, "", .cmp .eq before after⟩
    if ← prove (proof s (some same)) then return .equivalent
    return .unknown
  for c in changed.claims do
    unless ← prove (proof changed (some c)) do return .unknown
  return .survived xs

private def witness (s : Spec) (xs : Env) (before after : NumExpr) : String :=
  let args := (s.inputs.zip xs).map fun (x, v) => s!"{x.name}={x.display v}"
  s!"{String.intercalate "、" args}　元 {before.eval xs} → 変異 {after.eval xs}"

def run (s : Spec) : IO UInt32 := do
  let report ← verify s
  IO.println s!"仕様「{s.title}」　元の保証 {report.status}"
  unless report.success do return 1
  if s.actions.isEmpty then throw (IO.userError "変異を作れる操作がありません")
  let baseline := (samples s).filter s.accepts
  let refs := s.actions.zipIdx.map fun ((name, e, src), i) =>
    (name, {e with tree := Node.input (s.inputs.length + i), terms := 1}, src)
  let names := s.inputs.map Input.name ++ s.actions.map Prod.fst
  let mut killed := 0
  let mut survived := 0
  let mut equivalent := 0
  let mut unknown := 0
  for ((name, e, src), i) in s.actions.zipIdx do
    let localExpr ← IO.ofExcept (operation {s with actions := refs.take i} (rhs src))
    IO.println s!"操作　{src}"
    let mut seen : Std.HashSet String := {}
    seen := seen.insert (formula e.tree)
    for edit in Node.lit 0 :: edits s.inputs localExpr.tree do
      let tree := expand s edit
      let key := formula tree
      if seen.contains key then continue
      seen := seen.insert key
      let label := s!"{name} = {formatNode (fun n => names[n]?.getD "?") edit}"
      let changed ← IO.ofExcept (rebuild s i tree)
      match ← classify s changed baseline e.tree tree with
      | .killed line xs =>
        killed := killed + 1
        IO.println s!"  検出　{label}　保証 {line}行目　{witness s xs e.tree tree}"
      | .survived xs =>
        survived := survived + 1
        IO.println s!"  未検出　{label}　{witness s xs e.tree tree}"
      | .equivalent =>
        equivalent := equivalent + 1
        IO.println s!"  同値　{label}"
      | .unknown =>
        unknown := unknown + 1
        IO.println s!"  未判定　{label}"
  let total := killed + survived
  IO.println s!"変異 {total + equivalent + unknown}件　検出 {killed}　未検出 {survived}　同値 {equivalent}　未判定 {unknown}"
  if total > 0 && unknown == 0 then
    let score := (1000 * killed + total / 2) / total
    IO.println s!"ミューテーションスコア {score / 10}.{score % 10}%（{killed}/{total}）"
  else
    IO.println "ミューテーションスコア 算出不可"
  return if survived == 0 && unknown == 0 && killed > 0 then 0 else 1

end J2l.Mutation
