import Japanese2Lean.Model

namespace Jpl
private abbrev Result := Except String

private def trim (s : String) := s.trimAscii.toString
private def before (s suffix : String) := trim (s.dropEnd suffix.length).toString
private def split (s sep : String) : Result (String × String) :=
  match s.splitOn sep with
  | [a, b] => .ok (trim a, trim b)
  | _ => .error s!"「{sep}」で左右を区切ってください"

private def lookup (s : Spec) (name : String) : Option Expr := do
  if let some (_, e, _) := s.actions.find? (·.1 == name) then return e
  let i := s.inputs.findIdx (·.name == name)
  let x ← s.inputs[i]?
  return [(true, .input i name x.unit)]

private def checkName (s : Spec) (name : String) : Result Unit := do
  if name.isEmpty || name.toList.head?.any Char.isDigit ||
      name.toList.any (fun c => c.isWhitespace || "　+-=（）「」<>≤≥".contains c) then
    throw s!"項目名「{name}」を使えません"
  if (lookup s name).isSome then throw s!"「{name}」は定義済みです"

private def parseInput (s : Spec) (line : String) : Result Input := do
  let (name, ty) ← split line " は "
  checkName s name
  let (kind, u) ← match ty.splitOn "（" with
    | [k] => pure (k, "")
    | [k, v] => do
      unless v.endsWith "）" && v.length > 1 && (v.splitOn "）").length == 2 do
        throw "単位を（枚）のように書いてください"
      pure (trim k, before v "）")
    | _ => throw "単位を確認してください"
  let lower ← if kind == "整数" then pure none else do
    unless kind.endsWith "以上の整数" do throw "整数または「0以上の整数」の形式で指定してください"
    let some n := (before kind "以上の整数").toInt? | throw "下限は整数で指定してください"
    pure (some n)
  return ⟨name, lower, u⟩

def unitOf (e : Expr) : Result String := do
  let units : List String := e.filterMap fun (_, t) => match t with
    | .lit _ => none
    | .input _ _ u => some u
  match units.eraseDups with
  | [] => return ""
  | [u] => return u
  | _ => throw "異なる単位の項目を計算・比較できません"

private def expression (s : Spec) (src : String) : Result Expr := do
  let mut out : Expr := []
  let mut plus := true
  let mut operand := true
  for token in (src.splitOn " ").filter (· != "") do
    if operand then
      if let some n := token.toInt? then
        out := out ++ [(plus, .lit n)]
      else
        let some e := lookup s token | throw s!"「{token}」は未定義です。演算子の前後には空白が必要です"
        out := out ++ (if plus then e else e.map fun (p, t) => (!p, t))
      if out.length > 512 then throw "式を展開すると512項を超えます"
    else
      unless token == "+" || token == "-" do throw "項の間に + または - が必要です"
      plus := token == "+"
    operand := !operand
  if operand then throw "式に項が足りません"
  return out

private def condition (s : Spec) (n : Nat) (src : String) : Result Condition := do
  let (a, op, b) ← if src.contains " = " then do
    let (a,b) ← split src " = "
    pure (a, Op.eq, b)
  else do
    let (a,b) ← split src " は "
    let ops := [("以上", Op.ge), ("以下", .le), ("未満", .lt),
                ("より大きい", .gt), ("と等しい", .eq), ("と異なる", .ne)]
    let some (suffix, op) := ops.find? (fun (k, _) => b.endsWith k)
      | throw "比較条件の末尾に「以上」「以下」などが必要です"
    pure (a, op, before b suffix)
  let l ← expression s a
  let r ← expression s b
  let _ ← unitOf (l ++ r)
  return ⟨n, src, l, op, r⟩

private def addLine (s : Spec) (part n : Nat) (src : String) : Result Spec := do
  match part with
  | 1 => return {s with inputs := s.inputs ++ [← parseInput s src]}
  | 2 => return {s with assumptions := s.assumptions ++ [← condition s n src]}
  | 3 =>
    let (name, rhs) ← split src " = "
    checkName s name
    let e ← expression s rhs
    let _ ← unitOf e
    return {s with actions := s.actions ++ [(name, e, src)]}
  | 4 => return {s with claims := s.claims ++ [← condition s n src]}
  | _ => throw "「入力」から始めてください"

def parse (source : String) : Result Spec := do
  let mut s : Spec := {title := ""}
  let mut part := 0
  for (raw, i) in (source.splitOn "\n").zipIdx do
    let line := trim (raw.replace "　" " " |>.replace "\t" " ")
    if line.isEmpty || line.startsWith "#" then continue
    if s.title.isEmpty then
      unless line.startsWith "仕様「" && line.endsWith "」" && line.length > 4 do
        throw s!"{i+1}行目に 仕様「名前」 が必要です"
      s := {s with title := before (line.drop 3).toString "」"}
      continue
    let headers := ["入力", "前提", "操作", "保証"]
    let j := headers.findIdx (· == line)
    if j < headers.length then
      if j+1 ≤ part || (part == 0 && j != 0) then throw s!"{i+1}行目の見出しの順番が違います"
      part := j+1
    else
      s ← (addLine s part (i+1) line).mapError fun msg => s!"{i+1}行目 {msg}"
  if s.inputs.isEmpty || s.claims.isEmpty then throw "入力と保証をそれぞれ1件以上書いてください"
  return s
end Jpl
