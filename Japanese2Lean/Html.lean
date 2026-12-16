import Japanese2Lean.Verifier

namespace Jpl
namespace Html

private def esc (s : String) : String :=
  ((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;"

private def style := "
*{box-sizing:border-box}
body{margin:auto;max-width:920px;padding:5vw 4vw;background:#f5f6f9;color:#1b2a41;
font:16px/1.8 system-ui,sans-serif;overflow-wrap:anywhere}
header{border-top:5px solid #334d91;padding:1.5em 0}
h1{margin:.15em 0;font-size:clamp(24px,5vw,38px)}
h2{margin:0 0 .8em;font-size:19px}
small{color:#536383}
section,details{background:white;border:1px solid #dce1eb;border-radius:12px;
padding:clamp(14px,3vw,26px);margin:0 0 18px}
.ok{color:#09664c;background:#dcf6ed}
.warn{color:#863b12;background:#fff0da}
b{display:inline-block;padding:2px 10px;border-radius:6px;font-size:14px}
div,pre{overflow:auto}
table{border-collapse:collapse;width:100%;white-space:nowrap}
th,td{text-align:left;padding:9px 12px;border-bottom:1px solid #e4e9f1}
th{background:#f1f4fa}
summary{cursor:pointer;font-weight:bold}
pre{padding:16px;color:#e4edff;background:#172842;border-radius:8px}
"

private def row (cells : List String) (tag := "td") : String :=
  "<tr>" ++ String.join (cells.map fun x => s!"<{tag}>{esc x}</{tag}>") ++ "</tr>"

private def table (headers : List String) (rows : List (List String)) : String :=
  "<div><table><thead>" ++ row headers "th" ++ "</thead><tbody>" ++
    String.join (rows.map fun xs => row xs) ++ "</tbody></table></div>"

private def block (heading body : String) :=
  s!"<section><h2>{heading}</h2>{body}</section>"

private def exampleRow (s : Spec) (xs : Env) : List String := Id.run do
  let inputs := (s.inputs.zip xs).map fun (i,v) => i.display v
  let valid := s.accepts xs
  let actions := s.actions.map fun (_,e,_) =>
    if valid then s!"{Expr.eval e xs}{e.unit.getD ""}" else "—"
  let label := if !(s.inputs.zip xs).all (fun (i,x) => i.accepts x) then "入力範囲外"
    else if !valid then "前提を満たさない"
    else if s.claims.all (·.eval xs) then "保証成立" else "反例"
  return inputs ++ actions ++ [label]

private def examples (s : Spec) (r : Report) : String := Id.run do
  let rows := samples s
  let counters := r.results.filterMap fun (_,v) => match v with
    | .counter xs => some xs
    | _ => none
  let valid := rows.filter s.accepts
  -- Show both values of each flag when available, even if rows start with the same flag.
  let variations := s.inputs.zipIdx.flatMap fun (x,i) =>
    if x.flag then [0, 1].filterMap fun v => valid.find? (fun xs => xs[i]? == some v)
    else []
  -- Pair numeric boundaries with flag variations so a discount is visible on both sides.
  let boundaries := ((s.actions.flatMap fun (_,e,_) => e.tree.literals).eraseDups.take 2)
    |>.flatMap fun n => [n-1, n, n+1]
  let paired := (variations.eraseDups.take 4).flatMap fun xs =>
    boundaries.filterMap fun n => do
      let i := s.inputs.findIdx fun x => !x.flag
      if i ≥ xs.length then none else
        let candidate := xs.set i n
        if s.accepts candidate then some candidate else none
  let selected := (counters ++ paired ++ variations ++ valid.take 5 ++
    ((rows.filter fun xs => !s.accepts xs).take 4)).eraseDups
  let names := s.inputs.map (·.name) ++ s.actions.map (·.1) ++ ["判定"]
  return table names (selected.map (exampleRow s))

def render (s : Spec) (r : Report) (source : String) : String := Id.run do
  let title := esc s.title
  let cls := if r.success then "ok" else "warn"
  let mut html := "<!doctype html><html lang=ja><meta charset=utf-8>" ++
    "<meta http-equiv=Content-Security-Policy content=\"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'\">" ++
    "<meta name=viewport content='width=device-width, initial-scale=1'>" ++
    s!"<title>{title} ｜ japanese2lean</title><style>{style}</style><body>" ++
    s!"<header><small>japanese2lean　／　仕様の検証結果</small><h1>{title}</h1>" ++
    s!"<b class={cls}>{r.status}</b></header>"
  let inputs := s.inputs.zipIdx.map fun (x,i) =>
    [x.name, if x.flag then "真偽値（偽 = 0、真 = 1）" else (x.lower.map (fun n => s!"{n}以上の整数")).getD "整数", x.unit, s!"x{i}"]
  html := html ++ block "入力" (table ["項目", "範囲", "単位", "Lean"] inputs)
  let conditions := s.assumptions.map fun c => s!"<p>{esc c.source}</p>"
  html := html ++ block "前提" (if conditions.isEmpty then "入力の範囲以外に条件はありません。"
    else String.join conditions)
  if !s.actions.isEmpty then
    html := html ++ block "操作" (String.join (s.actions.map fun (_,_,src) => s!"<p>{esc src}</p>"))
  let mut claims := ""
  for (c,v) in r.results do
    let badge := if v matches .proven then "ok" else "warn"
    claims := claims ++ s!"<p><b class={badge}>{v.label}</b>　{esc c.source}　<small>{c.line}行目</small></p>"
    if let .counter xs := v then
      claims := claims ++ "<p>" ++ esc (String.intercalate "、" (valuesAt s xs)) ++ "</p>"
  html := html ++ block "保証" claims ++ block "具体例" (examples s r)
  let codes := if r.witness.isSome then s.claims.map (fun c => proof s (some c)) else [proof s none]
  html := html ++ "<details><summary>Lean の検証式</summary><p>反例が見つかった保証は証明を省略します。前提を満たす入力が見つからない場合は、前提から矛盾を導けるか調べます。</p><pre>" ++
    esc (String.intercalate "\n" codes) ++ "</pre></details>"
  return html ++ "<details><summary>元の仕様</summary><pre>" ++ esc source ++ "</pre></details></body></html>"
end Html
end Jpl
