import Japanese2Lean.Model

namespace J2l
private abbrev Result := Except String

private def trim (s : String) := s.trimAscii.toString
private def before (s suffix : String) := trim (s.dropEnd suffix.length).toString
private def split (s sep : String) : Result (String × String) :=
  match s.splitOn sep with
  | [a, b] => .ok (trim a, trim b)
  | _ => .error s!"「{sep}」で左右を区切ってください"

def checkName (s : Spec) (name : String) : Result Unit := do
  if name.isEmpty || name.toList.head?.any Char.isDigit ||
      name.toList.any (fun c => c.isWhitespace || "　+-=（）「」<>≤≥".contains c) then
    throw s!"項目名「{name}」を使えません"
  if s.inputs.any (·.name == name) || s.actions.any (·.1 == name) then throw s!"「{name}」は定義済みです"

private def parseInput (s : Spec) (line : String) : Result Input := do
  let (name, ty) ← split line " は "
  checkName s name
  if ty == "真偽値" then return ⟨name, none, "", true⟩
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
  return ⟨name, lower, u, false⟩

private def combineUnits (a b : Option String) : Result (Option String) := do
  if a.isSome && b.isSome && a != b then throw "異なる単位の項目を計算・比較できません"
  return a <|> b

private def atom (s : Spec) (token : String) : Result Expr := do
  if let some n := token.toInt? then return ⟨.lit n, none, 1⟩
  if let some (_, e, _) := s.actions.find? (·.1 == token) then return e
  let i := s.inputs.findIdx (·.name == token)
  let some x := s.inputs[i]? | throw s!"「{token}」は未定義です。演算子の前後には空白が必要です"
  if x.flag then throw s!"真偽値「{token}」を整数として使えません"
  return ⟨.input i, some x.unit, 1⟩

private def expression (s : Spec) (src : String) : Result Expr := do
  let first :: rest := (src.splitOn " ").filter (· != "") | throw "式に項が足りません"
  let mut out ← atom s first
  let mut op := ""
  for token in rest do
    if op.isEmpty then
      unless token == "+" || token == "-" do throw "項の間に + または - が必要です"
      op := token
    else
      let e ← atom s token
      let count := out.terms + e.terms
      if count > 512 then throw "式を展開すると512項を超えます"
      let tree := if op == "+" then Node.add out.tree e.tree else Node.sub out.tree e.tree
      out := ⟨tree, ← combineUnits out.unit e.unit, count⟩
      op := ""
  unless op.isEmpty do throw "式に項が足りません"
  return out

private def comparison (s : Spec) (src : String) : Result (Node .boolean) := do
  let flag := s.inputs.findIdx fun x => x.flag && x.name == src
  if flag < s.inputs.length then return .flag flag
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
  let _ ← combineUnits l.unit r.unit
  return .cmp op l.tree r.tree

private def chain (read : String → Result (Node .boolean)) (sep : String)
    (join : Node .boolean → Node .boolean → Node .boolean) (src : String) : Result (Node .boolean) := do
  let head :: rest := src.splitOn sep | throw "条件が必要です"
  let mut p ← read (trim head)
  for part in rest do p := join p (← read (trim part))
  return p

private def readPredicate (s : Spec) (src : String) : Result (Node .boolean) := do
  let single := fun (part : String) => do
    if part.startsWith "否定 " then
      return Node.neg (← comparison s (trim (part.drop 3).toString))
    comparison s part
  let disjunction := chain (chain single " かつ " .both) " または " .either
  if src.contains " ならば " then
    let (p,q) ← split src " ならば "
    return .implies (← disjunction p) (← disjunction q)
  disjunction src

private def predicate (s : Spec) (src : String) : Result (Node .boolean) :=
  -- Preserve previously valid names that contain the punctuation itself.
  match readPredicate s src with
  | .error msg =>
    if src.contains "ならば、" then readPredicate s (src.replace "ならば、" " ならば ")
    else .error msg
  | .ok p => .ok p

def condition (s : Spec) (n : Nat) (src : String) : Result Condition := do
  return ⟨n, src, ← predicate s src⟩

def operation (s : Spec) (rhs : String) : Result Expr := do
  unless rhs.startsWith "もし " do return ← expression s rhs
  let (guard, branches) ← split (rhs.drop 3).toString " なら "
  let (yes, no) ← split branches " それ以外 "
  let p ← predicate s guard
  let a ← expression s yes
  let b ← expression s no
  let count := p.terms + a.terms + b.terms
  if count > 512 then throw "式を展開すると512項を超えます"
  return ⟨.choose p a.tree b.tree, ← combineUnits a.unit b.unit, count⟩

private def addLine (s : Spec) (part n : Nat) (src : String) : Result Spec := do
  match part with
  | 1 => return {s with inputs := s.inputs ++ [← parseInput s src]}
  | 2 => return {s with assumptions := s.assumptions ++ [← condition s n src]}
  | 3 =>
    let name :: parts := src.splitOn " = " | throw "操作に = が必要です"
    let name := trim name
    let rhs := trim (String.intercalate " = " parts)
    checkName s name
    let e ← operation s rhs
    return {s with actions := s.actions ++ [(name, e, src)]}
  | 4 => return {s with claims := s.claims ++ [← condition s n src]}
  | _ => throw "「入力」から始めてください"

-- 一つの対象の性質を真偽値として共有する。主語の違う事実は混ぜない。
private def propertyNode (s : Spec) (word : String) : Result (Spec × Node .boolean) := do
  let negative := word.endsWith "ない"
  let name := if word.endsWith "がない" then before word "ない" ++ "ある"
    else if negative then before word "ない" ++ "る" else word
  if word == "ない" || word == "である" || word.isEmpty then throw "性質が必要です"
  let i := s.inputs.findIdx (·.name == name)
  let mut out := s
  if i == s.inputs.length then
    checkName s name
    out := {s with inputs := s.inputs ++ [⟨name, none, "", true⟩]}
  return (out, if negative then .neg (.flag i) else .flag i)

private def addFactLine (s : Spec) (subject : String) (part n : Nat) (src : String) :
    Result (Spec × String) := do
  let words := (src.splitOn " ").filter (· != "")
  if part == 1 then
    let (who, prop) ← match words with
      | [who, "は", kind, "である"] => pure (who, kind ++ "である")
      | [who, "は", prop] => pure (who, prop)
      | _ => throw "事実は「対象 は 分類 である」または「対象 は 性質」と書いてください"
    if !subject.isEmpty && subject != who then throw "一つの仕様の事実は同じ対象について書いてください"
    let (out, p) ← propertyNode s prop
    return ({out with assumptions := s.assumptions ++ [⟨n, src, p⟩]}, who)
  if subject.isEmpty then throw "事実を先に書いてください"
  let (lhs, rhs) ← match part, words with
    | 2, [kind, "には", prop] => pure (kind ++ "である", prop)
    | 3, [what, "は", prop] => do
      unless what.endsWith "もの" do throw "保証は「羽があるもの は 空を飛べる」の形で書いてください"
      pure (before what "もの", prop)
    | 2, _ => throw "規則は「分類 には 性質」と書いてください"
    | _, _ => throw "保証は「羽があるもの は 空を飛べる」の形で書いてください"
  let (out, a) ← propertyNode s lhs
  let (out, b) ← propertyNode out rhs
  let c : Condition := ⟨n, src, .implies a b⟩
  if part == 2 then return ({out with assumptions := s.assumptions ++ [c]}, subject)
  return ({out with claims := s.claims ++ [c]}, subject)

def parse (source : String) : Result Spec := do
  let mut s : Spec := {title := ""}
  let mut part := 0
  let mut facts := false
  let mut subject := ""
  for (raw, i) in (source.splitOn "\n").zipIdx do
    let line := trim (raw.replace "　" " " |>.replace "\t" " ")
    if line.isEmpty || line.startsWith "#" then continue
    if s.title.isEmpty then
      unless line.startsWith "仕様「" && line.endsWith "」" && line.length > 4 do
        throw s!"{i+1}行目に 仕様「名前」 が必要です"
      s := {s with title := before (line.drop 3).toString "」"}
      continue
    if part == 0 && line == "事実" then facts := true
    let headers := if facts then ["事実", "規則", "保証"] else ["入力", "前提", "操作", "保証"]
    let j := headers.findIdx (· == line)
    if j < headers.length then
      if j+1 ≤ part || (part == 0 && j != 0) then throw s!"{i+1}行目の見出しの順番が違います"
      part := j+1
    else if facts then
      let (next, who) ← (addFactLine s subject part (i+1) line).mapError fun msg => s!"{i+1}行目 {msg}"
      s := next
      subject := who
    else
      s ← (addLine s part (i+1) line).mapError fun msg => s!"{i+1}行目 {msg}"
  if facts && (subject.isEmpty || s.claims.isEmpty) then throw "事実と保証をそれぞれ1件以上書いてください"
  if s.inputs.isEmpty || s.claims.isEmpty then throw "入力と保証をそれぞれ1件以上書いてください"
  return s
end J2l
