#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT

expect_mutation() {
  local status=0
  bin/j2l mutate "$2" >"$tmp/report" 2>&1 || status=$?
  if [[ "$status" != "$1" ]] || ! grep -Fq "$3" "$tmp/report"; then
    cat "$tmp/report"
    exit 1
  fi
}

# Keep the operation fixed and remove only the conservation guarantee.
ticket=examples/チケット購入.j2l
expect_mutation 0 "$ticket" 'ミューテーションスコア 100.0%'
sed '/購入後の在庫数 + 購入枚数 = 在庫数/d' "$ticket" >"$tmp/weak"
expect_mutation 1 "$tmp/weak" '未検出　購入後の在庫数 = (在庫数 + 購入枚数)'
grep -Fq '未検出　購入後の在庫数 = 在庫数' "$tmp/report"
grep -Fq '元 0 → 変異 2' "$tmp/report"

# A defect in the first operation must reach the final guarantee via the
# second operation. The unrelated input in yen must never replace a count.
cat >"$tmp/chain" <<'SPEC'
仕様「発送後の在庫」
  入力
    在庫数 は 1以上の整数（個）
    単価 は 1以上の整数（円）
  操作
    発送後の在庫数 = 在庫数 - 1
    棚卸しの個数 = 発送後の在庫数 + 0
  保証
    棚卸しの個数 + 1 = 在庫数
SPEC
expect_mutation 0 "$tmp/chain" '検出　発送後の在庫数 = (在庫数 + (1 : Int))'
grep -Fq '同値　棚卸しの個数 = 発送後の在庫数' "$tmp/report"
if grep -Fq '= (単価 ' "$tmp/report"; then exit 1; fi

# Sampling only reaches zero. Lean cannot prove equality with constant zero
# because twenty is also allowed.
cat >"$tmp/unknown" <<'SPEC'
仕様「入庫した個数」
  入力
    入庫数 は 0以上の整数（個）
  前提
    入庫数 = 0 または 入庫数 = 5 + 5 + 5 + 5
  操作
    入庫後の在庫数 = 入庫数
  保証
    入庫後の在庫数 = 入庫数
SPEC
expect_mutation 1 "$tmp/unknown" '未判定　入庫後の在庫数'
grep -Fq '算出不可' "$tmp/report"

expect_mutation 0 examples/商品購入.j2l '同値　注文後の在庫数'
grep -Fq '注文数 < 在庫数' "$tmp/report"
sed '/購入枚数 は 在庫数 以下/d' "$ticket" >"$tmp/invalid"
expect_mutation 1 "$tmp/invalid" '元の保証 反例あり'
if grep -Fq 'ミューテーションスコア' "$tmp/report"; then exit 1; fi
expect_mutation 2 examples/年齢制限.j2l '操作がありません'
expect_mutation 2 examples/systems/販売.j2l 'システムには対応していません'
