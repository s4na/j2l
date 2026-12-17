#!/usr/bin/env bash
# リポジトリの直下で make build の後に実行する。
set -euo pipefail
d=examples/field-visibility
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

check_fields() {
  jq --slurpfile contract "$d/contract.json" -f "$d/fields.jq" "$1" > "$tmp/fields.json"
  bin/j2l audit std:response --events "$tmp/fields.json" --require 管理者がカードを読む --require 一般利用者がカードを読む
}

check_card() {
  bin/j2l audit "$d/fields.json" --events "$tmp/fields.json"
}

compare_replies() {
  jq -s -f "$d/privacy.jq" "$1" "$2" |
    bin/j2l audit std:privacy --events - --require 共有相手への応答
}

expect_violation() {
  local property=$1 status=0
  shift
  "$@" > "$tmp/result" || status=$?
  cat "$tmp/result"
  test "$status" = 1
  grep -F '違反' "$tmp/result" | grep -Fq "$property"
}

echo '1. 利用者ごとに返却項目を検査し、HTTP 契約とも照合する'
check_fields "$d/trace.json"
check_card
bin/j2l refine-http "$d/contract.json" "$d/trace.json"

echo '管理者にメモを返し忘れると、標準の検査は通るがカードのルールに違反する'
jq 'del(.exchanges[] | select(.request.actor == 10) | .response.body.json.internal_note)' \
  "$d/trace.json" > "$tmp/missing.json"
check_fields "$tmp/missing.json"
expect_violation カード.返却項目 check_card

echo '2. 共有相手の応答に管理用メモを加える'
jq '(.exchanges[] | select(.request.actor == 11) | .response.body.json).internal_note = "確認中"' \
  "$d/trace.json" > "$tmp/extra.json"
expect_violation 出力.閲覧範囲 check_fields "$tmp/extra.json"
expect_violation カード.返却項目 check_card
status=0
bin/j2l refine-http "$d/contract.json" "$tmp/extra.json" > "$tmp/result" || status=$?
cat "$tmp/result"
test "$status" = 1
grep -Fq '"operation":"一般利用者がカードを読む"' "$tmp/result"
grep -Fq '"path":["response","body","json","internal_note"]' "$tmp/result"
grep -Fq '"reason":"unexpected_key"' "$tmp/result"

echo '3. 管理用メモを変更しても共有相手への応答が変わらないことを確かめる'
jq '(.exchanges[] | select(.request.actor == 10) | .response.body.json).internal_note = "完了"' \
  "$d/trace.json" > "$tmp/after.json"
compare_replies "$d/trace.json" "$tmp/after.json"

echo '4. メモをタイトルに混ぜると、項目の検査は通るが応答の比較で違反になる'
for stage in before after; do
  input="$d/trace.json"
  if [ "$stage" = after ]; then input="$tmp/after.json"; fi
  jq '(.exchanges[] | select(.request.actor == 10) | .response.body.json.internal_note) as $note
      | (.exchanges[] | select(.request.actor == 11) | .response.body.json.title) += $note' \
    "$input" > "$tmp/$stage-leak.json"
  check_fields "$tmp/$stage-leak.json"
  check_card
  bin/j2l refine-http "$d/contract.json" "$tmp/$stage-leak.json"
done
expect_violation Web.機密情報 compare_replies "$tmp/before-leak.json" "$tmp/after-leak.json"

echo '5. カードを返す条件とメモを返す条件を証明する'
bin/j2l check "$d/管理用メモ.j2l"

echo '6. メモを返す条件から管理者の確認を外し、反例を探す'
sed 's/カードを返す = 1 かつ 管理者 なら/カードを返す = 1 なら/' "$d/管理用メモ.j2l" > "$tmp/変更版.j2l"
status=0
bin/j2l check "$tmp/変更版.j2l" > "$tmp/report" || status=$?
cat "$tmp/report"
test "$status" = 1
grep -Fq '反例あり' "$tmp/report"
grep -E '管理者 = 偽.*メモを返す = 1' "$tmp/report" > /dev/null
