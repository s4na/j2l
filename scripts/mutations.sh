#!/usr/bin/env bash
# Run from the repository root after make build.
set -euo pipefail
tmp=$(mktemp -d adapters/mutants.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
src=adapters/goimpl/commerce_test.go
target="$tmp/commerce_test.go"
cp "$src" "$target"
run() {
  go test -count=1 -v -run "^TestCommerceMapped$/^$1$" "./$tmp" >"$tmp/log" 2>&1
}
for scenario in 更新 購入; do
  run "$scenario" || { cat "$tmp/log"; exit 1; }
  grep -q '件一致' "$tmp/log" || { cat "$tmp/log"; exit 1; }
done

total=0
caught=0
check_result() {
  total=$((total + 1))
  if run "$1"; then
    grep -q '件一致' "$tmp/log" || { cat "$tmp/log"; exit 1; }
    echo "未検出  $2"
  elif grep -Eq 'cases=[0-9]+ err=.+ \[.*\]: 期待値 -?[0-9]+、実測値 -?[0-9]+' "$tmp/log"; then
    caught=$((caught + 1))
    echo "検出  $2"
  else
    cat "$tmp/log"
    exit 1
  fi
}
mutate() {
  sed "$3" "$src" >"$target"
  if cmp -s "$target" "$src"; then echo "変更箇所がありません  $2"; exit 1; fi
  check_result "$1" "$2"
}
mutate 更新 解約判定を削除 's/if cancelled || alreadyPaid/if alreadyPaid/'
mutate 更新 入金済みの判定を削除 's/cancelled || alreadyPaid ||/cancelled ||/'
mutate 更新 決済失敗でも入金 's/alreadyPaid || !paid/alreadyPaid/'
mutate 更新 金額を変更 's/return 980/return 981/'
mutate 購入 在庫ちょうどで拒否 's/quantity > stock/quantity >= stock/'
mutate 購入 過剰販売 's/ || quantity > stock//'
mutate 購入 負の注文で在庫増加 's/quantity <= 0 || //'
mutate 購入 決済失敗でも販売 's/if !paid || quantity/if quantity/'
# Swap two int64 bindings. Type checking alone cannot detect this.
sed 's/"stock"/"TEMP"/g;s/"quantity"/"stock"/g;s/"TEMP"/"quantity"/g' \
  examples/checkout.names.json >"$tmp/checkout.names.json"
sed 's|"../../examples/" + tc.table|"" + tc.table|' "$src" >"$target"
check_result 購入 注文数と在庫数の対応を交換

# A valid change to the operation must refute a guarantee, not just fail to parse.
sed '/今回の入金額 = もし/s/今月分の入金済み または //' examples/サブスク更新.jpl >"$tmp/renewal.jpl"
total=$((total + 1))
status=0
bin/jpl check "$tmp/renewal.jpl" >"$tmp/log" 2>&1 || status=$?
if [[ $status == 1 ]] && grep -q '反例あり' "$tmp/log"; then
  caught=$((caught + 1))
  echo '検出  仕様から入金済みの判定を削除'
elif [[ $status == 0 ]]; then
  echo '未検出  仕様から入金済みの判定を削除'
else
  cat "$tmp/log"
  exit 1
fi
# Both the implementation and the weakened specification allow double charging.
# First establish that the ordinary comparison succeeds. Then the independent
# expectation must expose the same incorrect result on both sides.
sed '/^    今月分の入金済みならば/d' "$tmp/renewal.jpl" >"$tmp/サブスク更新.jpl"
sed -e 's/if cancelled || alreadyPaid/if cancelled/' \
    -e 's|"../../examples/"+tc.spec|tc.spec|' "$src" >"$target"
run 更新 || { cat "$tmp/log"; exit 1; }
grep -q '8 件一致' "$tmp/log"
sed 's|../../examples/サブスク更新.jpl|サブスク更新.jpl|' \
  adapters/goimpl/independent_test.go >"$tmp/independent_test.go"
total=$((total + 1))
if go test -count=1 -v -run '^TestIndependentExamples$/^更新$' "./$tmp" >"$tmp/log" 2>&1; then
  echo '未検出  仕様と実装が同じ二重課金を許可'
elif grep -Fq '独立した期待値 0、仕様 980、実装 980' "$tmp/log"; then
  caught=$((caught + 1))
  echo '検出  仕様と実装が同じ二重課金を許可'
else
  cat "$tmp/log"
  exit 1
fi
echo "検出 $caught/$total"
test "$caught" = "$total"
