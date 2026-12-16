#!/usr/bin/env bash
# リポジトリの直下で make build の後に実行する。
set -euo pipefail
d=examples/field-visibility
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo '1. カードを返す条件とメモを返す条件を証明する'
bin/jpl check "$d/管理用メモ.jpl"

echo '2. メモを返す条件から管理者の確認を外し、反例を探す'
sed 's/カードを返す = 1 かつ 管理者 なら/カードを返す = 1 なら/' "$d/管理用メモ.jpl" > "$tmp/変更版.jpl"
status=0
bin/jpl check "$tmp/変更版.jpl" > "$tmp/report" || status=$?
cat "$tmp/report"
test "$status" = 1
grep -Fq '反例あり' "$tmp/report"
grep -E '管理者 = 偽.*メモを返す = 1' "$tmp/report" > /dev/null

echo '3. Lean で応答を組み立て、管理者と一般利用者の記録に照らす'
lake env lean --run "$d/Visibility.lean" "$d/trace.json"
bin/jpl refine-http "$d/contract.json" "$d/trace.json"

echo '4. 一般利用者の応答に管理用メモの項目を加える'
sed 's/"title": "会議の準備"}/"title": "会議の準備", "internal_note": "確認中"}/' \
  "$d/trace.json" > "$tmp/extra.json"
status=0
bin/jpl refine-http "$d/contract.json" "$tmp/extra.json" > "$tmp/result" || status=$?
cat "$tmp/result"
test "$status" = 1
grep -Fq '"operation":"一般利用者がカードを読む"' "$tmp/result"
grep -Fq '"path":["response","body","json","internal_note"]' "$tmp/result"
grep -Fq '"reason":"unexpected_key"' "$tmp/result"

echo '5. タイトルにメモを混ぜると、項目名と型の検査は通ってしまう'
lake env lean --run "$d/Visibility.lean" "$d/trace.json" --wrong-title > "$tmp/title.json"
grep -Fq '"title":"会議の準備確認中"' "$tmp/title.json"
bin/jpl refine-http "$d/contract.json" "$tmp/title.json"
echo 'メモの変更で一般利用者の応答が変わることは、Lean の title_counterexample で確認できます。'
