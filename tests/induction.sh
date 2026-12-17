#!/usr/bin/env bash
set -eu
model=tests/fizzy/history.j2l
tmp=$(mktemp)
trap 'rm "$tmp"' EXIT

expect_induct() {
  local want=$1 file=$2 message=$3 status=0 output
  output=$(bin/j2l induct "$file" 2>&1) || status=$?
  if [[ $status != "$want" || $output != *"$message"* || $output == *反例あり* ||
        ( $status != 0 && $output == *証明済み* ) ||
        ( $status == 2 && $output == *未証明* ) ]]; then
    echo "induct $file: expected $want ($message), got $status" >&2
    echo "$output" >&2
    exit 1
  fi
}

bin/j2l lint "$model"
bin/j2l fmt -check "$model"
expect_induct 0 "$model" '不変条件・事後条件を証明済み'

# On the 65,537th change the total freezes, but individual counts still rise.
sed 's/更新 履歴合計 = もし /更新 履歴合計 = もし 履歴合計 は 65536未満 かつ /' "$model" > "$tmp"
expect_induct 1 "$tmp" 未証明
lake env lean --run tests/InductionComparison.lean "$model" "$tmp"

# Check the initial state and both kinds of postcondition independently.
sed 's/初期 履歴合計 = 0/初期 履歴合計 = 1/' "$model" > "$tmp"
expect_induct 1 "$tmp" 未証明
sed 's/確定後 完了 = 1/確定後 完了 = 0/' "$model" > "$tmp"
expect_induct 1 "$tmp" 未証明
sed 's/ロールバック後 完了 = 変更前.完了 /ロールバック後 完了 = 変更前.完了 + 1 /' "$model" > "$tmp"
expect_induct 1 "$tmp" 未証明

# The property is true, but the induction hypothesis allows the unreachable
# state -1. A failed proof is not evidence of a failing execution.
count_model() {
  cat > "$tmp" <<MODEL
システム「2件ずつ登録する」
  初期 件数 = 0
  不変 $1

  操作「2件登録する」
    更新 件数 = 件数 + 2
MODEL
}
count_model '件数 は 1と異なる'
expect_induct 1 "$tmp" 未証明
count_model '件数 は 0以上 かつ 件数 は 1と異なる'
expect_induct 0 "$tmp" '不変条件を証明済み'

# Safety can hold even when an operation is never enabled.
sed 's/前提 在庫 は 1以上/前提 在庫 は 10以上/' examples/systems/販売.j2l > "$tmp"
expect_induct 0 "$tmp" '到達するかは確認していません'
expect_induct 2 tests/models/terminal.j2l 常にいずれ
expect_induct 2 examples/年齢制限.j2l システム用
# An unavailable Lean executable is a tool failure.
PATH="$tmp" expect_induct 2 "$model" lean
