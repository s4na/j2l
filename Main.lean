import Japanese2Lean.Html

open Jpl

private def run (args : List String) : IO UInt32 := do
  let [cmd, file] := args | throw (IO.userError "使い方  jpl (check|html) ファイル.jpl")
  unless cmd == "check" || cmd == "html" do
    throw (IO.userError "使い方  jpl (check|html) ファイル.jpl")
  let source ← IO.FS.readFile file
  let s ← IO.ofExcept ((parse source).mapError ("仕様エラー　" ++ ·))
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
