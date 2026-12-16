#!/usr/bin/env bash
set -eu
bin=bin/jpl
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

expect() {
  local result=0
  "$bin" check "$2" > "$dir/out" 2>&1 || result=$?
  if [[ $result != "$1" ]] || ! grep -Fq -- "$3" "$dir/out"; then
    cat "$dir/out"
    echo "失敗 $2 ($result)" >&2
    exit 1
  fi
}

for file in examples/*.jpl; do expect 0 "$file" 証明済み; done
ticket=examples/チケット購入.jpl
age=examples/年齢制限.jpl
sed '/購入枚数 は 在庫数/d' "$ticket" > "$dir/oversell"
expect 1 "$dir/oversell" '購入後の在庫数 = -1枚'
grep -q 証明済み "$dir/out"
sed 's/18以上/18以上\
  年齢 は 18未満/' "$age" > "$dir/empty"
expect 1 "$dir/empty" 前提矛盾
sed 's/年齢 は 18以上/年齢 + 年齢 = 100/' "$age" > "$dir/unknown"
expect 1 "$dir/unknown" 前提を満たす入力を確認できません
cat > "$dir/many" <<'SPEC'
仕様「複数入力」
入力
  a は 0以上の整数
  b は 0以上の整数
  c は 0以上の整数
  d は 0以上の整数
  e は 0以上の整数
前提
  a は 1以上
保証
  a は 0以上
SPEC
expect 0 "$dir/many" 証明済み
sed 's/17より大きい/18より大きい/' "$age" > "$dir/boundary"
expect 1 "$dir/boundary" '年齢 = 18歳'
sed 's/1以上の整数（枚）/1以上の整数（円）/' "$ticket" > "$dir/unit"
expect 2 "$dir/unit" 異なる単位
sed 's/在庫数 - 購入枚数/在庫数 - 支払額/' "$ticket" > "$dir/name"
expect 2 "$dir/name" '11行目'
sed 's/年齢制限/<script>/' "$age" > "$dir/markup"
"$bin" html "$dir/markup" > "$dir/report"
grep -Fq '&lt;script&gt;' "$dir/report"
if grep -Fq '<script>' "$dir/report"; then exit 1; fi
for n in 17 18 19; do grep -q ">${n}歳<" "$dir/report"; done
$bin lint examples/*.jpl
$bin fmt -check examples/*.jpl
sed 's/^  *//' "$age" > "$dir/raw"
$bin fmt "$dir/raw" | cmp - "$age"
$bin fmt -check "$dir/raw" > "$dir/out" && exit 1
grep -Fq "$dir/raw" "$dir/out"
$bin fmt -w "$dir/raw"
cmp "$dir/raw" "$age"
cp "$dir/unit" "$dir/original"
if $bin fmt -w "$dir/unit" 2> "$dir/out"; then exit 1; fi
cmp "$dir/unit" "$dir/original"
grep -q 異なる単位 "$dir/out"
echo 'すべてのテストに成功しました。'
