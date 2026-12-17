import Japanese2Lean.StoryCommand
import Japanese2Lean.Assess
import Japanese2Lean.HttpCommand
import Japanese2Lean.Quint
import Japanese2Lean.Explore
import Japanese2Lean.Induct
import Japanese2Lean.Replay
import Japanese2Lean.RefineCommand
import Japanese2Lean.Html
import Japanese2Lean.Cases
import Japanese2Lean.Mutation

open J2l

private def run (args : List String) : IO UInt32 := do
  if let ["story", file] := args then
    let plan ← IO.ofExcept (Story.parsePlan (← IO.FS.readFile file))
    let (code, report) ← IO.ofExcept (Story.inspect plan (← (← IO.getStdin).readToEnd))
    IO.println report.compress
    return code
  if args == ["refine-http"] then
    let (ok, result) ← IO.ofExcept (Http.refineHttp (← (← IO.getStdin).readToEnd))
    IO.println result.compress
    return if ok then 0 else 1
  if let ["assess", file] := args then
    let m ← IO.ofExcept (Machine.parseModel (← IO.FS.readFile file))
    let src ← (← IO.getStdin).readToEnd
    return ← Machine.assess m (if src.isEmpty then none else some src)
  if args == ["parse"] then
    let source ← (← IO.getStdin).readToEnd
    let result :=
      if Story.isStory source then (Story.parsePlan source).map (fun _ => ())
      else if Machine.isMachine source then (Machine.parseModel source).map (fun _ => ())
      else (parse source).map (fun _ => ())
    if let .error msg := result then
      IO.eprintln msg
      return 1
    return 0
  if let [mode, file] := args then
    if mode == "replay" || mode == "refine" then
      let m ← IO.ofExcept (Machine.parseModel (← IO.FS.readFile file))
      let input ← (← IO.getStdin).readToEnd
      let (ok, result) ← if mode == "refine" then Refinement.refine m input
                         else IO.ofExcept (Machine.replay m input)
      IO.println result.compress
      return if ok then 0 else 1
  if let ["quint", file] := args then
    let m ← IO.ofExcept (Machine.parseModel (← IO.FS.readFile file))
    IO.print (Machine.quintSource m)
    return 0
  if let "cases" :: file :: action :: hints := args then
    let s ← IO.ofExcept (parse (← IO.FS.readFile file))
    IO.println (← casesJson s action hints)
    return 0
  let [cmd, file] := args | throw (IO.userError "使い方  j2l (check|mutate|html|explore|induct) ファイル.j2l")
  unless cmd == "mutate" || cmd == "check" || cmd == "html" || cmd == "explore" || cmd == "induct" do
    throw (IO.userError "使い方  j2l (check|mutate|html|explore|induct) ファイル.j2l")
  let source ← IO.FS.readFile file
  if Story.isStory source then
    throw (IO.userError "ユーザーストーリーは実行記録と照合します。j2l story FILE TRACE.json を使ってください")
  if Machine.isMachine source then
    if cmd == "mutate" then throw (IO.userError "mutate は「仕様」用です。システムには対応していません")
    if cmd == "html" then throw (IO.userError "システムのHTML出力には未対応です")
    let model ← IO.ofExcept (Machine.parseModel source)
    if cmd == "induct" then return ← Machine.induct model
    return ← Machine.check model (cmd == "explore")
  if cmd == "explore" || cmd == "induct" then throw (IO.userError s!"{cmd} はシステム用です")
  let s ← IO.ofExcept ((parse source).mapError ("仕様エラー　" ++ ·))
  if cmd == "mutate" then return ← Mutation.run s
  let r ← verify s
  if cmd == "html" then
    IO.println (Html.render s r source)
  else
    IO.println s!"{s.title}　{r.status}"
    for (c, v) in r.results do
      IO.println s!"  {c.line}行目　{v.label}　{c.source}"
      if let .counter xs := v then IO.println ("    " ++ String.intercalate "、" (valuesAt s xs))
  return if r.success then 0 else 1

def main (args : List String) : IO UInt32 := do
  try run args catch e =>
    IO.eprintln e
    return 2
