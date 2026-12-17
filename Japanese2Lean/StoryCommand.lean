import Japanese2Lean.Story
import Lean.Data.Json

namespace J2l.Story
open Lean (Json toJson)

structure Plan where
  title : String
  paths : List String

private def lines (src : String) : List String :=
  ((src.splitOn "\n").map fun s => s.trimAscii.toString).filter fun l =>
    !l.isEmpty && !l.startsWith "#"

def isStory (src : String) : Bool :=
  (lines src).head?.any (·.startsWith "ユーザーストーリー「")

-- 空白だけの名前と、JSONの復号で別の値が同じ置換文字になりうる記録を除く。
private def validName (s : String) : Bool :=
  !s.contains '\uFFFD' && s.toList.any fun c =>
    let n := c.toNat
    !(n ≤ 0x20 || (0x7F ≤ n && n ≤ 0xA0) || n == 0x1680 ||
      (0x2000 ≤ n && n ≤ 0x200B) || [0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF].contains n)

private def quoted (line tag : String) : Except String String := do
  let start := tag ++ "「"
  unless line.startsWith start && line.endsWith "」" do throw s!"{tag}の名前を「」で囲んでください"
  let name := ((line.drop start.length).dropEnd 1).toString
  if !validName name || name.trimAscii.toString != name || name.contains '」' || name.contains '「' then
    throw s!"{tag}の名前を確認してください"
  return name

def parsePlan (src : String) : Except String Plan := do
  let title :: rule :: rest := lines src | throw "ユーザーストーリー、保証、経路が必要です"
  let name ← quoted title "ユーザーストーリー"
  unless rule == "保証 一度だけ確定し、再開後にその結果を確認できる" do
    throw "「保証 一度だけ確定し、再開後にその結果を確認できる」を指定してください"
  let paths ← rest.mapM (quoted · "経路")
  if paths.isEmpty || paths.eraseDups != paths then throw "重複しない経路を1件以上指定してください"
  return ⟨name, paths⟩

-- Never include raw evidence or decoder excerpts in diagnostics.
private def keys (j : Json) (expected : List String) : Except String Unit := do
  let .obj fields := j | throw "記録にはオブジェクトが必要です"
  unless fields.size == expected.length && fields.toList.all (fun (k, _) => expected.contains k) do
    throw "記録の必須項目の不足または未定義の項目があります"

private def get (j : Json) (key : String) : Except String Json :=
  (j.getObjVal? key).mapError fun _ => "記録の項目が不足しています"

private def identifier (j : Json) : Except String String := do
  let .str s := j | throw "識別子には文字列が必要です"
  unless validName s do throw "識別子に空の値、空白だけの値、置換文字は使えません"
  return s

private def evidence (j : Json) : Except String Evidence := do
  keys j ["committed", "shown"]
  let .arr ids ← get j "committed" | throw "確定した結果のIDを配列で渡してください"
  let shown ← get j "shown"
  return ⟨← ids.toList.mapM identifier, ← if shown == .null then pure none else some <$> identifier shown⟩

def inspect (plan : Plan) (input : String) : Except String (UInt32 × Json) := do
  let .ok (.arr rows) := Json.parse input | throw "実行記録は JSON 配列で渡してください"
  let mut seen := []
  let mut results := #[]
  let mut failed := false
  for row in rows do
    keys row ["path", "before", "after"]
    let path ← identifier (← get row "path")
    unless plan.paths.contains path do throw "仕様にない経路です"
    let b ← evidence (← get row "before")
    let a ← evidence (← get row "after")
    let ok := checkRun b a
    failed := failed || !ok
    seen := path :: seen
    results := results.push <| Json.mkObj [
      ("path", toJson path), ("status", toJson (if ok then "実行確認" else "違反")),
      ("safe", toJson (checkPending b)), ("completed", toJson (checkCompletion b a))]
  let missing := plan.paths.filter (!seen.contains ·)
  let code := if failed then 1 else if missing.isEmpty then 0 else 2
  return (code, Json.mkObj [
    ("story", toJson plan.title), ("required", toJson plan.paths.length),
    ("observed", toJson (plan.paths.length - missing.length)), ("missing", toJson missing),
    ("status", toJson (if failed then "違反" else if missing.isEmpty then "実行確認" else "未確認")),
    ("results", .arr results)])

end J2l.Story
