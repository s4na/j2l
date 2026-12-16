# このテストでは ID 10 が管理者、ID 11 が共有相手。
[.exchanges[] | {
  operation,
  allowed: true,
  present: (.response.body.json != null),
  allowedFields: (if .request.actor == 10 then ["id", "title", "internal_note"]
                  elif .request.actor == 11 then ["id", "title"]
                  else error("対象外の利用者です") end),
  fields: (.response.body.json | keys)
}]
