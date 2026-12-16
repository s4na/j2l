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
if $bin cases "$dir/oversell" 購入後の在庫数 > "$dir/json" 2> "$dir/error"; then exit 1; fi
test ! -s "$dir/json"
grep -q 反例あり "$dir/error"
if $bin cases "$ticket" 不明 > "$dir/json" 2> "$dir/error"; then exit 1; fi
grep -q 不明 "$dir/error"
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
discount=examples/会員割引.jpl
sed 's/10000以上 なら /10000より大きい なら /' "$discount" > "$dir/off"
expect 1 "$dir/off" '会員 = 真、購入金額 = 10000円、割引額 = 0'
sed 's/購入金額 - 割引額/購入金額 - 会員/' "$discount" > "$dir/type"
expect 2 "$dir/type" '整数として使えません'
if $bin lint "$dir/type" 2> "$dir/out"; then exit 1; fi
grep -q '真偽値' "$dir/out"
sed 's/それ以外 0//' "$discount" > "$dir/branch"
expect 2 "$dir/branch" 'それ以外'
cat > "$dir/logic" <<'SPEC'
仕様「権限」
入力
  管理者 は 真偽値
  編集者 は 真偽値
  所有者 は 真偽値
操作
  許可 = もし 管理者 または 編集者 かつ 所有者 なら 1 それ以外 0
保証
  管理者 ならば 許可 = 1
  否定 管理者 かつ 否定 所有者 ならば 許可 = 0
  許可 = 1 ならば 管理者 または 編集者
SPEC
expect 0 "$dir/logic" 証明済み
sed 's/^操作/前提\
  管理者\
  否定 管理者\
操作/' "$dir/logic" > "$dir/contradiction"
expect 1 "$dir/contradiction" 前提矛盾
$bin html "$discount" > "$dir/discount.html"
grep -q '>真<' "$dir/discount.html"
grep -q '>偽<' "$dir/discount.html"
grep -Fq '<td>真</td><td>10000円</td><td>1000</td><td>9000円</td>' "$dir/discount.html"
grep -Fq '<td>偽</td><td>10000円</td><td>0</td><td>10000円</td>' "$dir/discount.html"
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
