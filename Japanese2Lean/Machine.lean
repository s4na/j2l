import Japanese2Lean.Verifier

namespace J2l
namespace Machine

structure Action where
  name : String
  transaction : Bool
  guards : List Condition := []
  writes : List (Nat × Expr) := []
  post : List Condition := []
  rollback : List Condition := []

structure Model where
  title : String
  fields : List Input := []
  initial : Env := []
  invariants : List Condition := []
  recurring : List Condition := []
  actions : List Action := []

private def trim (s : String) := s.trimAscii.toString
private def tailOf (s key : String) := trim (s.drop key.length).toString
private def assignment (s : String) : Except String (String × String) := do
  let name :: rhs := s.splitOn " = " | throw "代入式が必要です"
  if rhs.isEmpty then throw "代入式が必要です"
  return (trim name, trim (String.intercalate " = " rhs))

private def title (s key : String) : Except String String := do
  unless s.startsWith key && s.endsWith "」" do throw "名前を「」で囲んでください"
  let name := trim ((s.drop key.length).dropEnd 1).toString
  if name.isEmpty then throw "名前が必要です"
  return name

private def add (m : Model) (src : String) (line : Nat) : Except String Model := do
  let s : Spec := { title := m.title, inputs := m.fields }
  if src.startsWith "操作「" || src.startsWith "トランザクション「" then
    if m.invariants.isEmpty then throw "先に不変条件を書いてください"
    let tx := src.startsWith "トランザクション「"
    let name ← title src (if tx then "トランザクション「" else "操作「")
    if name.endsWith "（取消）" then throw "（取消）は自動生成する操作名です"
    if m.actions.any (·.name == name) then throw "操作名が重複しています"
    return {m with actions := m.actions ++ [{ name, transaction := tx }]}
  if m.actions.isEmpty then
    if src.startsWith "初期 " then
      unless m.invariants.isEmpty && m.recurring.isEmpty do throw "初期値は条件より先に書いてください"
      let (name, raw) ← assignment (tailOf src "初期 ")
      checkName s name
      if name.startsWith "変更前." then throw "変更前. は予約済みです"
      let some value := raw.toInt? | throw "初期値は整数で指定してください"
      return {m with fields := m.fields ++ [⟨name, none, "", false⟩], initial := m.initial ++ [value]}
    if m.fields.isEmpty then throw "初期値が必要です"
    if src.startsWith "不変 " then
      return {m with invariants := m.invariants ++ [← condition s line (tailOf src "不変 ")]}
    if src.startsWith "常にいずれ " then
      return {m with recurring := m.recurring ++ [← condition s line (tailOf src "常にいずれ ")]}
    throw "初期、不変、常にいずれ、操作、トランザクションのいずれかが必要です"
  let some a := m.actions.getLast? | throw "操作が必要です"
  let postSpec := {s with inputs := (m.fields.map fun x => {x with name := "変更前." ++ x.name}) ++ m.fields}
  let updated ← if src.startsWith "前提 " then do
      pure {a with guards := a.guards ++ [← condition s line (tailOf src "前提 ")]}
    else if src.startsWith "更新 " then do
      let (key, rhs) ← assignment (tailOf src "更新 ")
      let i := m.fields.findIdx (·.name == key)
      if i == m.fields.length || a.writes.any (·.1 == i) then throw s!"「{key}」は未定義か更新が重複しています"
      pure {a with writes := a.writes ++ [(i, ← operation s rhs)]}
    else if src.startsWith "確定後 " then do
      pure {a with post := a.post ++ [← condition postSpec line (tailOf src "確定後 ")]}
    else if src.startsWith "ロールバック後 " && a.transaction then do
      pure {a with rollback := a.rollback ++ [← condition postSpec line (tailOf src "ロールバック後 ")]}
    else throw "操作内の宣言を確認してください"
  return {m with actions := m.actions.dropLast ++ [updated]}

def isMachine (src : String) : Bool :=
  let lines := (src.splitOn "\n").map fun l => trim (l.replace "　" " ")
  (lines.find? (fun l => !l.isEmpty && !l.startsWith "#")).any (·.startsWith "システム「")

def parseModel (src : String) : Except String Model := do
  let mut m : Model := {title := ""}
  for (raw,i) in (src.splitOn "\n").zipIdx do
    let l := trim ((raw.replace "　" " ").replace "\t" " ")
    if l.isEmpty || l.startsWith "#" then continue
    if m.title.isEmpty then
      m := {m with title := ← title l "システム「"}
    else
      m ← (add m l (i+1)).mapError fun err => s!"{i+1}行目 {err}"
  if m.actions.isEmpty then throw "操作が必要です"
  for a in m.actions do
    if a.writes.isEmpty then throw s!"「{a.name}」には更新が必要です"
  return m

structure Edge where
  label : String
  guards : List Condition
  next : List (Node .number)
  post : List Condition

def edges (m : Model) : List Edge :=
  let ids := m.fields.zipIdx.map fun (_,i) => Node.input i
  m.actions.flatMap fun a =>
    let next := ids.zipIdx.map fun (x,i) =>
      ((a.writes.find? (·.1 == i)).map (·.2.tree)).getD x
    let commit : Edge := ⟨a.name, a.guards, next, a.post⟩
    if a.transaction then [commit, ⟨a.name ++ "（取消）", a.guards, ids, a.rollback⟩] else [commit]

-- Only generated variables, decimal integers and trusted operators enter the proof.
def inductionCode (m : Model) : String := Id.run do
  let n := m.fields.length
  let vars := (List.range n).map fun i => s!"x{i}"
  let args := String.intercalate " " vars
  let binders := s!"({args} : Int)"
  let inv := String.intercalate " ∧ " (m.invariants.map fun c => formula c.tree)
  let mut code := "inductive Reach : " ++ String.join (List.replicate n "Int → ") ++ "Prop where\n"
  code := code ++ "  | start : Reach " ++ String.intercalate " " (m.initial.map fun x => s!"({x})") ++ "\n"
  let mut posts := ""
  for (e,k) in (edges m).zipIdx do
    let guards := String.join (e.guards.zipIdx.map fun (c,i) => s!" (_g{i} : {formula c.tree})")
    let params := s!"{binders} (h : Reach {args}){guards}"
    let updates := String.intercalate " " (e.next.map fun t => s!"({formula t})")
    code := code ++ s!"  | step{k} {params} : Reach {updates}\n"
    let after := String.join (e.next.zipIdx.map fun (t,i) => s!" (x{n+i} : Int) (_e{i} : x{n+i} = {formula t})")
    for c in e.post do
      posts := posts ++ s!"example {params}{after} : {formula c.tree} := by\n  have := preserved {args} h\n  omega\n"
  return code ++ s!"theorem preserved {binders} (h : Reach {args}) : {inv} := by\n  induction h <;> omega\n" ++ posts

end Machine
end J2l
