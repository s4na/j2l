# 許可項目は HTTP 契約から、実際の項目は応答から取り出す。
[.exchanges[] |
  $contract[0].operations[.operation] as $rule |
  if .request.actor != $rule.request.actor.const then error("操作と利用者が一致しません") else . end |
  {
    operation,
    allowed: true,
    present: (.response.body.json != null),
    allowedFields: ($rule.response.body.object.json.object | keys),
    fields: ((.response.body.json // {}) | keys)
  }]
