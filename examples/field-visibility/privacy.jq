# HTTP 契約で共有相手に許可した項目を、キーの順序に左右されない形で比較する。
def visible:
  [.exchanges[] | select(.request.actor == 11) | .response]
  | if length != 1 then error("共有相手の応答が1件必要です") else .[0] end
  | {status, id: .body.json.id, title: .body.json.title}
  | tojson;

if length != 2 then error("変更前と変更後の記録が必要です") else . end
| [{operation: "共有相手への応答", before: (.[0] | visible), after: (.[1] | visible)}]
