import Japanese2Lean.Verifier

open Jpl

def main (args : List String) : IO UInt32 := do
  let ["check", file] := args | do
    IO.eprintln "使い方  jpl check ファイル.jpl"
    return 2
  let parsed := parse (← IO.FS.readFile file)
  if let .error msg := parsed then
    IO.eprintln s!"仕様エラー　{msg}"
    return 2
  let .ok s := parsed | return 2
  let r ← verify s
  IO.println s!"{s.title}　{r.status}"
  for (c, v) in r.results do
    IO.println s!"  {c.line}行目　{v.label}　{c.source}"
    if let .counter xs := v then IO.println ("    " ++ String.intercalate "、" (valuesAt s xs))
  return if r.success then 0 else 1
