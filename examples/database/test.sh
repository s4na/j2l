#!/usr/bin/env bash
# Run from the repository root. The same assertions apply to all three clients.
set -euo pipefail
export J2L_DB="${1:?mysql or postgres}"
: "${J2L_DB_PASSWORD:?set the password for the local j2l test user}"
case "$J2L_DB" in
  mysql) export J2L_DB_PORT=${J2L_DB_PORT:-3306} ;;
  postgres)
    # A libpq service or hostaddr can override a host name, even 127.0.0.1.
    unset PGSERVICE PGHOSTADDR PGHOST PGPORT
    export J2L_DB_PORT=${J2L_DB_PORT:-5432}
    ;;
  *) exit 2 ;;
esac
[[ $J2L_DB_PORT =~ ^[1-9][0-9]{0,4}$ && $J2L_DB_PORT -le 65535 ]] || exit 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

audit() {
  local plan=$1 case_name=$2 expected=$3 records=$4 status=0
  bin/j2l audit "$plan" --events - --json <<< "$records" > "$tmp/report" || status=$?
  local want=0
  if [[ $expected != '[]' ]]; then want=1; fi
  if [[ $status != "$want" ]] || ! jq -e --argjson expected "$expected" '
    (.results | length > 0) and
    all(.results[]; .status == "実行確認" or .status == "違反") and
    ([.results[] | select(.status == "違反") | .property] | sort) == ($expected | sort)
  ' "$tmp/report" >/dev/null; then
    echo "$J2L_DB $client $case_name: expected $expected, exit $status" >&2
    cat "$tmp/report" >&2
    exit 1
  fi
  echo "$J2L_DB $client $case_name $expected"
}

rollback() {
  jq -sc --argjson i "$1" '[{operation:"insert",success:false,before:.[0][0],after:.[$i][0],
    expected:{rows:5,distinctKeys:5,linkedRows:5}} | del(.before.operation,.after.operation)]' "$tmp/events"
}

shift
if [[ $# == 0 ]]; then set -- direct go rails; fi
for client in "$@"; do
  case "$client" in
    direct) bash examples/database/direct.sh ;;
    go) go run -tags databases ./examples/database ;;
    rails) (cd examples/demo-rails-app && BUNDLE_WITH=databases bundle exec ruby ../database/rails.rb) ;;
    *) exit 2 ;;
  esac > "$tmp/events"
  # Five snapshots in order, followed by the three application lookups.
  jq -s -e --arg client "$client" '
    length == (if $client == "direct" then 5 else 8 end) and
    [.[0:5][][0].rows] == [3,3,3,3,4]
  ' "$tmp/events" >/dev/null
  audit std:integrity 正常 '[]' "$(sed -n '1p' "$tmp/events")"
  audit std:integrity 注文番号の重複 '["DB.キーの一意性"]' "$(sed -n '2p' "$tmp/events")"
  audit std:integrity 参照先の欠落 '["DB.参照先の存在"]' "$(sed -n '3p' "$tmp/events")"

  audit std:atomicity ロールバック '[]' "$(rollback 3)"
  audit std:atomicity 一部だけ確定 '["DB.一括更新"]' "$(rollback 4)"
  if [[ $client != direct ]]; then
    audit std:sql 引数で検索 '[]' "$(jq -sc '.[5:7]' "$tmp/events")"
    audit std:sql 固定値を直接記載 '["SQL.値の分離","SQL.文の一致"]' "$(jq -sc '[.[5],.[7]]' "$tmp/events")"
  fi
  if [[ $client == rails ]]; then
    (cd examples/demo-rails-app && BUNDLE_WITH=databases bundle exec ruby records_test.rb --database)
  fi
done
