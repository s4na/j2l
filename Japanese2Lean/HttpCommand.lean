import Japanese2Lean.Http

namespace J2l.Http
open Lean (Json toJson)

private abbrev Read := Except String

-- The built-in JSON getters may quote their input in an error. Never pass a
-- decoder error through to the CLI, even for a malformed trace.
private def fields (j : Json) : Read Bindings := do
  let .obj obj := j | throw "オブジェクトが必要です"
  return obj.toList

private def get (j : Json) (k : String) : Read Json :=
  (j.getObjVal? k).mapError fun _ => "必須項目がありません"

private def nameOf (j : Json) : Read String := do
  let .str s := j | throw "文字列が必要です"
  if s.trimAscii.isEmpty then throw "空の名前は使えません"
  return s

private def exactKeys (j : Json) (keys : List String) : Read Unit := do
  let input ← fields j
  unless input.length == keys.length && input.all (fun p => keys.contains p.1) do
    throw "必須項目の不足または未定義の項目があります"

private def required (xs : List (String × Shape)) : Shape :=
  .object (xs.map fun (k, s) => (k, true, s))

private def record (xs : Bindings) : Read Shape := do
  for (_, v) in xs do
    match v with
    | .arr _ | .obj _ => throw "状態と副作用の各項目には単一の値が必要です"
    | _ => pure ()
  return required (xs.map fun (k, v) => (k, .atom (.const v)))

private def schema (j : Json) : Read Shape :=
  (parseShape j).mapError fun _ => "項目の型と必須・任意の指定を確認してください"

private def bindingsOf (types values : Json) : Read Bindings := do
  let declarations ← fields types
  exactKeys values (declarations.map Prod.fst)
  for (key, ty) in declarations do
    if key.trimAscii.isEmpty || key.startsWith "before." || key.startsWith "after." then
      throw "参照名が空か、状態の参照名と重なっています"
    let .str _ := ty | throw "参照先の型には基本型を指定してください"
    let s ← schema ty
    unless (check s [] (← get values key)).isNone do throw "参照先の型が一致しません"
  fields values

private def objectOf (j : Json) : Read Shape := do
  let .object xs ← schema j | throw "項目を object で指定してください"
  return .object xs

private def headersOf (j : Json) (env : Bindings) : Read Shape := do
  let .object xs ← objectOf j | throw "ヘッダーの指定を確認してください"
  for (k, _, s) in xs do
    unless !k.isEmpty && k.all (fun c => c.isLower || c.isDigit || "!#$%&'*+-.^_`|~".toList.contains c) do
      throw "ヘッダー名は小文字で指定してください"
    match s with
    | .atom .string | .atom (.const (.str _)) => pure ()
    | .atom (.ref key) =>
      let some (.str _) := env.lookup key | throw "ヘッダーの参照先には文字列が必要です"
      pure ()
    | _ => throw "ヘッダー値は文字列で指定してください"
  return .object xs

private def bodyOf (j : Json) (empty : Bool := false) : Read Shape := do
  let .object xs ← objectOf j | throw "本文の指定を確認してください"
  match xs with
  | [] => pure ()
  | [("json", true, _)] => if empty then throw "この応答に本文は指定できません"
  | _ => throw "本文は空の object か、必須の json を一つ指定してください"
  return .object xs

private def requestOf (j : Json) (env : Bindings) : Read (String × Shape) := do
  exactKeys j ["method", "path", "actor", "query", "headers", "body"]
  let verb ← nameOf (← get j "method")
  unless verb.all Char.isUpper do throw "メソッドは英大文字で指定してください"
  let path ← get j "path"
  let pathShape ← match path with
    | .str _ => pure (Shape.atom (.const path))
    | _ => schema path
  let url ← match pathShape with
    | .atom (.const (.str p)) => pure p
    | .atom (.ref k) => do
      let some (.str p) := env.lookup k | throw "パスの参照先がありません"
      pure p
    | _ => throw "パスまたはその参照先が必要です"
  unless url.startsWith "/" && !url.contains '?' && !url.contains '#' do
    throw "パスにはクエリとフラグメントを含めないでください"
  let actor ← schema (← get j "actor")
  match actor with
  | .atom (.ref _) | .atom (.const _) => pure ()
  | _ => throw "利用者は参照か定数で指定してください"
  return (verb, required [
    ("method", .atom (.const (.str verb))), ("path", pathShape), ("actor", actor),
    ("query", ← objectOf (← get j "query")), ("headers", ← headersOf (← get j "headers") env),
    ("body", ← bodyOf (← get j "body"))])

private def responseOf (j : Json) (verb : String) (env : Bindings) : Read Shape := do
  exactKeys j ["status", "headers", "body"]
  let n ← ((← get j "status").getNat?).mapError fun _ => "ステータスには整数が必要です"
  unless 100 ≤ n && n ≤ 599 do throw "ステータスが範囲外です"
  let empty := verb == "HEAD" || n < 200 || [204, 205, 304].contains n
  return required [
    ("status", .atom (.const (toJson n))), ("headers", ← headersOf (← get j "headers") env),
    ("body", ← bodyOf (← get j "body") empty)]

private structure State where
  name : String
  values : Bindings
  shape : Shape

private def statesOf (j : Json) : Read (List State) := do
  let states ← (← fields j).mapM fun (name, v) => do
    let xs ← fields v
    return State.mk name xs (← record xs)
  let first :: _ := states | throw "状態を一つ以上指定してください"
  for s in states do
    if s.name.trimAscii.isEmpty || s.values.map Prod.fst != first.values.map Prod.fst then
      throw "状態名と各状態の項目を確認してください"
    if states.any (fun t => s.name != t.name && (check s.shape [] (Json.mkObj t.values)).isNone) then
      throw "観測値が同じ状態を区別できません"
  return states

private def stateEnv (name : String) (s : State) : Bindings :=
  s.values.map fun (k, v) => (name ++ "." ++ k, v)

private def contractOf (ops : Json) (states : List State) (bindings : Bindings) : Read Contract := do
  let declarations ← fields ops
  if declarations.isEmpty then throw "操作が必要です"
  let names := states.map State.name
  let mut rules := []
  for (label, op) in declarations do
    if label.trimAscii.isEmpty then throw "操作名が必要です"
    exactKeys op ["request", "response", "transitions"]
    let (verb, request) ← requestOf (← get op "request") bindings
    let response ← responseOf (← get op "response") verb bindings
    let transitions ← get op "transitions"
    exactKeys transitions names
    for src in states do
      let edge ← get transitions src.name
      exactKeys edge ["to", "effects"]
      let target ← nameOf (← get edge "to")
      let some dst := states.find? (·.name == target) | throw "遷移先が未定義です"
      let env := bindings ++ stateEnv "before" src ++ stateEnv "after" dst
      let shape := required [
        ("operation", .atom (.const (.str label))), ("before", src.shape), ("after", dst.shape),
        ("effects", ← record (← fields (← get edge "effects"))),
        ("request", request), ("response", response)]
      unless shape.refs.all (fun k => (env.lookup k).isSome) do throw "未定義の参照があります"
      rules := Rule.mk src.name label target env shape :: rules
  return ⟨names, declarations.map Prod.fst, rules⟩

private def sampleOf (c : Contract) (states : List State) (row : Json) : Read (Sample c) := do
  let op ← nameOf (← get row "operation")
  let before ← get row "before"
  let some src := states.find? (fun s => (check s.shape [] before).isNone)
    | throw "記録の操作前の状態が未定義です"
  let some rule := c.rules.attach.find? (fun r => r.val.source == src.name && r.val.label == op)
    | throw "記録の操作が未定義です"
  return ⟨rule.val, rule.property, row⟩

def refineHttp (input : String) : Read (Bool × Json) := do
  let .ok (.arr #[spec, evidence]) := Json.parse input | throw "仕様と記録の JSON を確認してください"
  exactKeys spec ["bindings", "states", "operations"]
  let more := (evidence.getObjVal? "observations").toOption
  exactKeys evidence (["bindings", "exchanges"] ++ if more.isSome then ["observations"] else [])
  let env ← bindingsOf (← get spec "bindings") (← get evidence "bindings")
  let states ← statesOf (← get spec "states")
  let c ← contractOf (← get spec "operations") states env
  let .arr rows ← get evidence "exchanges" | throw "記録には配列が必要です"
  let table ← rows.toList.mapM (sampleOf c states)
  unless complete c table do throw "状態と操作の組ごとに記録が一件必要です"
  -- Additional requests (e.g. reads after writes) must pass the same rules.
  -- They cannot supply a missing entry or hide a duplicate in the main table.
  let .arr extra := more.getD (.arr #[]) | throw "追加記録には配列が必要です"
  let observations ← extra.toList.mapM (sampleOf c states)
  if let some f := inspectTable (table ++ observations) then
    return (false, Json.mkObj [
      ("status", .str "不一致"), ("operation", .str f.operation), ("state", .str f.state),
      ("path", toJson f.error.path), ("reason", .str f.error.reason)])
  let result := [("status", Json.str "一致"), ("states", toJson states.length), ("exchanges", toJson table.length)]
  let counts := if more.isSome then [("observations", toJson observations.length)] else []
  return (true, Json.mkObj (result ++ counts))

end J2l.Http
