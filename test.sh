#!/usr/bin/env bash
set -eu
bin=bin/j2l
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

for file in examples/*.j2l; do expect 0 "$file" 証明済み; done
for file in examples/intro/*.j2l; do expect 1 "$file" 反例あり; done
penguin=examples/intro/ペンギン.j2l
expect 1 "$penguin" '鳥である = 真、空を飛べる = 偽、羽がある = 真'
sed 's/羽があるもの は 空を飛べる/鳥であるもの は 羽がある/' "$penguin" > "$dir/bird"
expect 0 "$dir/bird" 証明済み
sed 's/空を飛べない/羽がない/' "$penguin" > "$dir/wing"
expect 1 "$dir/wing" 前提矛盾
sed 's/ペンギン は 空/ツバメ は 空/' "$penguin" > "$dir/mixed"
expect 2 "$dir/mixed" 同じ対象
ticket=examples/チケット購入.j2l
age=examples/年齢制限.j2l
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
discount=examples/会員割引.j2l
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
sed 's/ ならば /ならば、/g' "$dir/logic" > "$dir/implication"
expect 0 "$dir/implication" 証明済み
sed 's/管理者ならば、許可 = 1/管理者ならば、許可 = 0/' "$dir/implication" > "$dir/reversed"
expect 1 "$dir/reversed" 反例あり
sed 's/管理者ならば、/管理者ならば、所有者ならば、/' "$dir/implication" > "$dir/chained"
expect 2 "$dir/chained" 'ならば'
# Existing names containing the punctuation still denote a single input.
sed 's/管理者/管理者ならば、本人/g' "$dir/logic" > "$dir/name-with-comma"
expect 0 "$dir/name-with-comma" 証明済み
sed 's/ ならば /ならば、/g' examples/systems/投稿の公開範囲.j2l > "$dir/visibility"
expect 0 "$dir/visibility" '8状態 28遷移'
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
$bin lint examples/*.j2l examples/intro/*.j2l examples/rails-password/*.j2l
$bin fmt -check examples/*.j2l examples/intro/*.j2l examples/rails-password/*.j2l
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
$bin lint examples/systems/*.j2l
$bin fmt -check examples/systems/*.j2l
expect 0 examples/systems/投稿の公開範囲.j2l '8状態 28遷移'
sed 's/更新 共有相手が読める = 一般の人が読める/更新 共有相手が読める = 共有相手が読める/' examples/systems/投稿の公開範囲.j2l > "$dir/leak"
expect 1 "$dir/leak" '初期 → チームに共有 → 共有相手がチームを抜ける'
expect 0 examples/systems/販売.j2l '4状態 12遷移'
expect 0 examples/systems/再試行.j2l '全到達状態で確認'
expect 1 tests/models/race.j2l 'Aが確認 → Bが確認 → Aが確定 → Bが確定'
sed 's/更新 応答済 = 1/更新 応答済 = 0/' examples/systems/再試行.j2l > "$dir/loop"
expect 1 "$dir/loop" '繰り返し'
sed 's/ロールバック後 販売済 = 変更前.販売済/ロールバック後 販売済 = 変更前.販売済 + 1/' examples/systems/販売.j2l > "$dir/rollback"
expect 1 "$dir/rollback" '購入（取消）'
sed 's/前提 在庫 は 1以上/前提 在庫 は 10以上/' examples/systems/販売.j2l > "$dir/dead"
expect 1 "$dir/dead" 到達不能
cat > "$dir/growing" <<'SPEC'
システム「増加」
初期 回数 = 0
不変 回数 は 0以上
操作「追加」
更新 回数 = 回数 + 1
SPEC
expect 1 "$dir/growing" 探索未完了
sed 's/更新 回数 = 回数 + 1/更新 回数 = 回数 + 1\
更新 回数 = 0/' "$dir/growing" > "$dir/duplicate"
expect 2 "$dir/duplicate" 重複
bash tests/framework.sh
bash tests/profiles.sh
bash tests/trace-replay.sh
bash tests/assess.sh
bash tests/engine-soundness.sh
bash tests/induction.sh
bash tests/refinement.sh
bash tests/http.sh
bash examples/purchase-story/test.sh
bin/j2l fmt -check examples/field-visibility/管理用メモ.j2l
bin/j2l lint examples/field-visibility/管理用メモ.j2l
bash examples/field-visibility/run.sh
lake env lean --run examples/field-visibility/Visibility.lean examples/field-visibility/trace.json
lake env lean --run examples/field-visibility/Visibility.lean examples/field-visibility/trace.json --wrong-title > "$dir/title.json"
grep -Fq '"title":"会議の準備確認中"' "$dir/title.json"
bin/j2l refine-http examples/field-visibility/contract.json "$dir/title.json"
lake build Japanese2Lean.AssociationTable
lake env lean tests/AssociationComparison.lean
bash tests/mutate.sh
bash scripts/mutations.sh
echo 'すべてのテストに成功しました。'
