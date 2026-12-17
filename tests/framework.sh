#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dir=examples/framework
for file in tests/fizzy/*.j2l libraries/*/*.j2llib "$dir"/*.j2llib "$dir"/*.j2l; do
  bin/j2l lint "$file"
  bin/j2l fmt -check "$file"
done
bin/j2l libraries > "$tmp/list"
grep -Fq 'Web.認証(' "$tmp/list"
# Application policies must be loaded explicitly, never as built-ins.
if grep -Eq '^(販売|クラウド)\.' "$tmp/list"; then exit 1; fi
for name in commerce/sales infrastructure/cloud; do
  if bin/j2l libraries "std:$name" 2>"$tmp/error"; then exit 1; fi
  grep -Fq "$dir/${name##*/}.j2llib" "$tmp/error"
done
bin/j2l inventory examples/demo-go-app/main.go > "$tmp/ops"
grep -Fq 'main.go#shop.apply' "$tmp/ops"
bin/j2l audit "$dir/model.json"
bin/j2l audit "$dir/web-model.json"
bin/j2l expand "$dir/web-model.json" > "$tmp/session.j2l"
bin/j2l check "$tmp/session.j2l"
bin/j2l audit "$dir/web.json" --events "$dir/events.json"
bin/j2l audit "$dir/infra.json" --terraform "$dir/plan.json"

reject() {
  local status=0
  local message=$1
  shift
  bin/j2l audit "$@" --json > "$tmp/report" || status=$?
  test "$status" = 1
  grep -Fq "$message" "$tmp/report"
}
reject 未確認 "$dir/web.json"
sed 's/"now":9/"now":10/' "$dir/events.json" > "$tmp/events"
reject 違反 "$dir/web.json" --events "$tmp/events"
sed 's/"id":true/"capacity":true/' "$dir/plan.json" > "$tmp/plan"
reject 未確認 "$dir/infra.json" --terraform "$tmp/plan"
cp "$dir/web-model.json" "$tmp/"
sed '/更新 編集許可 = 0/d' "$dir/セッション.j2l" > "$tmp/セッション.j2l"
bin/j2l check "$tmp/セッション.j2l"
reject 反例あり "$tmp/web-model.json"
cat > "$tmp/input.j2l" <<'SPEC'
仕様「購入後の在庫」
入力
  在庫 は 0以上の整数
  枚数 は 1以上の整数
操作
  残り = 在庫 - 枚数
保証
  在庫 は 0以上
SPEC
cp "$dir/sales.j2llib" "$tmp/"
cat > "$tmp/order.json" <<'JSON'
{"imports":["sales.j2llib"],"model":"input.j2l","checks":[
  {"operation":"保証","property":"販売.購入","args":{"購入前":"在庫","枚数":"枚数","購入後":"残り"}}
]}
JSON
bin/j2l check "$tmp/input.j2l"
reject 反例あり "$tmp/order.json"
bin/j2l audit "$dir/history.json" --events "$dir/history-events.json"
for change in 's/"許可":false/"許可":true/' 's/"金額":20/"金額":21/' 's/"操作者":"a"/"操作者":"b"/' 's/"決済":"p1"/"決済":"p3"/'; do
  sed "$change" "$dir/history-events.json" > "$tmp/history"
  reject 違反 "$dir/history.json" --events "$tmp/history"
done
bin/j2l audit "$dir/cloud.json" --terraform "$dir/cloud-plan.json"
for change in 's/"test"/"other"/' 's/"ttl":300/"ttl":601/' 's/"update"/"create","delete"/'; do
  sed "$change" "$dir/cloud-plan.json" > "$tmp/cloud"
  reject 違反 "$dir/cloud.json" --terraform "$tmp/cloud"
done

# The same concept checks observations and constrains the independent sales model.
bin/j2l audit "$dir/予約.j2llib" --events "$dir/reservations.json"
bin/j2l audit "$dir/reservation-model.json"
sed 's/販売枚数 + 残席数 == 定員/販売枚数 + 残席数 < 定員/' "$dir/予約.j2llib" > "$tmp/予約.j2llib"
cp examples/systems/販売.j2l "$tmp/販売.j2l"
jq '.model = "販売.j2l"' "$dir/reservation-model.json" > "$tmp/model.json"
reject 反例あり "$tmp/model.json"
reject 違反 "$tmp/予約.j2llib" --events "$dir/reservations.json"
