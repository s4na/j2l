#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dir=examples/framework
for file in tests/fizzy/*.jpl libraries/*/*.jpllib "$dir"/*.jpllib "$dir"/*.jpl; do
  bin/jpl lint "$file"
  bin/jpl fmt -check "$file"
done
bin/jpl libraries > "$tmp/list"
grep -Fq 'Web.認証(' "$tmp/list"
# Application policies must be loaded explicitly, never as built-ins.
if grep -Eq '^(販売|クラウド)\.' "$tmp/list"; then exit 1; fi
for name in commerce/sales infrastructure/cloud; do
  if bin/jpl libraries "std:$name" 2>"$tmp/error"; then exit 1; fi
  grep -Fq "$dir/${name##*/}.jpllib" "$tmp/error"
done
bin/jpl inventory tests/demo-go-app/main.go > "$tmp/ops"
grep -Fq 'main.go#shop.apply' "$tmp/ops"
bin/jpl audit "$dir/model.json"
bin/jpl audit "$dir/web-model.json"
bin/jpl expand "$dir/web-model.json" > "$tmp/session.jpl"
bin/jpl check "$tmp/session.jpl"
bin/jpl audit "$dir/web.json" --events "$dir/events.json"
bin/jpl audit "$dir/infra.json" --terraform "$dir/plan.json"

reject() {
  local status=0
  local message=$1
  shift
  bin/jpl audit "$@" --json > "$tmp/report" || status=$?
  test "$status" = 1
  grep -Fq "$message" "$tmp/report"
}
reject 未確認 "$dir/web.json"
sed 's/"now":9/"now":10/' "$dir/events.json" > "$tmp/events"
reject 違反 "$dir/web.json" --events "$tmp/events"
sed 's/"id":true/"capacity":true/' "$dir/plan.json" > "$tmp/plan"
reject 未確認 "$dir/infra.json" --terraform "$tmp/plan"
cp "$dir/web-model.json" "$tmp/"
sed '/更新 編集許可 = 0/d' "$dir/セッション.jpl" > "$tmp/セッション.jpl"
bin/jpl check "$tmp/セッション.jpl"
reject 反例あり "$tmp/web-model.json"
cat > "$tmp/input.jpl" <<'SPEC'
仕様「購入後の在庫」
入力
  在庫 は 0以上の整数
  枚数 は 1以上の整数
操作
  残り = 在庫 - 枚数
保証
  在庫 は 0以上
SPEC
cp "$dir/sales.jpllib" "$tmp/"
cat > "$tmp/order.json" <<'JSON'
{"imports":["sales.jpllib"],"model":"input.jpl","checks":[
  {"operation":"保証","property":"販売.購入","args":{"購入前":"在庫","枚数":"枚数","購入後":"残り"}}
]}
JSON
bin/jpl check "$tmp/input.jpl"
reject 反例あり "$tmp/order.json"
bin/jpl audit "$dir/history.json" --events "$dir/history-events.json"
for change in 's/"許可":false/"許可":true/' 's/"金額":20/"金額":21/' 's/"操作者":"a"/"操作者":"b"/' 's/"決済":"p1"/"決済":"p3"/'; do
  sed "$change" "$dir/history-events.json" > "$tmp/history"
  reject 違反 "$dir/history.json" --events "$tmp/history"
done
bin/jpl audit "$dir/cloud.json" --terraform "$dir/cloud-plan.json"
for change in 's/"test"/"other"/' 's/"ttl":300/"ttl":601/' 's/"update"/"create","delete"/'; do
  sed "$change" "$dir/cloud-plan.json" > "$tmp/cloud"
  reject 違反 "$dir/cloud.json" --terraform "$tmp/cloud"
done

# The same concept checks observations and constrains the independent sales model.
bin/jpl audit "$dir/予約.jpllib" --events "$dir/reservations.json"
bin/jpl audit "$dir/reservation-model.json"
sed 's/販売枚数 + 残席数 == 定員/販売枚数 + 残席数 < 定員/' "$dir/予約.jpllib" > "$tmp/予約.jpllib"
cp systems/販売.jpl "$tmp/販売.jpl"
jq '.model = "販売.jpl"' "$dir/reservation-model.json" > "$tmp/model.json"
reject 反例あり "$tmp/model.json"
reject 違反 "$tmp/予約.jpllib" --events "$dir/reservations.json"
