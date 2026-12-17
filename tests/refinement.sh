#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Two alternating operators, with no upper bound on the number of changes.
cat > "$tmp/model" <<'SPEC'
システム「当番の交代」
  初期 担当者 = 0
  初期 交代回数 = 0
  不変 担当者 は 0以上 かつ 担当者 は 1以下
  不変 交代回数 は 0以上

  トランザクション「交代する」
    更新 担当者 = 1 - 担当者
    更新 交代回数 = 交代回数 + 1
    確定後 担当者 は 変更前.担当者 と異なる
    ロールバック後 交代回数 = 変更前.交代回数
SPEC
cat > "$tmp/machine" <<'JSON'
{
  "initial":"a",
  "states":{"a":{"担当者":0},"b":{"担当者":1}},
  "counters":["交代回数"],
  "transitions":[
    {"from":"a","operation":"交代する","to":"b","delta":{"交代回数":1}},
    {"from":"a","operation":"交代する（取消）","to":"a","delta":{"交代回数":0}},
    {"from":"b","operation":"交代する","to":"a","delta":{"交代回数":1}},
    {"from":"b","operation":"交代する（取消）","to":"b","delta":{"交代回数":0}}
  ]
}
JSON

refine() {
  local model=$1 machine=$2 want=$3 status=0
  shift 3
  bin/j2l refine "$model" "$machine" > "$tmp/out" 2> "$tmp/err" || status=$?
  if [[ $status != "$want" ]]; then
    echo "refine: expected exit $want, got $status" >&2
    cat "$model" "$machine" "$tmp/out" "$tmp/err" >&2
    exit 1
  fi
  if [[ $want != 0 ]] && grep -Fq '証明済み' "$tmp/out"; then
    cat "$tmp/out" >&2
    exit 1
  fi
  for field in "$@"; do
    if ! grep -Eq "$field"'[,}]' "$tmp/out"; then
      echo "refine: missing $field" >&2
      cat "$machine" "$tmp/out" "$tmp/err" >&2
      exit 1
    fi
  done
}

refine "$tmp/model" "$tmp/machine" 0 '"status":"条件付きで証明済み"' '"states":2' '"transitions":4'
sed 's/"initial":"a"/"initial":"b"/' "$tmp/machine" > "$tmp/other"
refine "$tmp/model" "$tmp/other" 1 '"status":"不一致"'

# The second committed action is the first one with an incorrect increment.
sed '/"from":"b","operation":"交代する"/s/"交代回数":1/"交代回数":2/' "$tmp/machine" > "$tmp/other"
refine "$tmp/model" "$tmp/other" 1 '"status":"不一致"' '"from":"b"' '"operation":"交代する"' '"field":"交代回数"' \
  '"expected":2' '"actual":3' '"steps":\["交代する","交代する"\]'

# The first visit to each operator agrees. On returning to a with count 2,
# x+x+1 diverges from x+1. Sampling one path per state cannot prove agreement.
sed 's/交代回数 + 1/もし 担当者 = 0 なら 交代回数 + 交代回数 + 1 それ以外 交代回数 + 1/' "$tmp/model" > "$tmp/double"
refine "$tmp/double" "$tmp/machine" 1 '"status":"未証明"'

# Matching transitions cannot rescue an invariant broken by the second change.
sed 's/不変 交代回数 は 0以上/不変 交代回数 は 1以下/' "$tmp/model" > "$tmp/invalid"
refine "$tmp/invalid" "$tmp/machine" 1 '"status":"未証明"'

for change in \
  '/"from":"a","operation":"交代する（取消）"/d' \
  's/"from":"b","operation":"交代する"/"from":"a","operation":"交代する"/' \
  's/"operation":"交代する"/"operation":"未定義"/' \
  's/"to":"a"/"to":"不明"/' \
  's/"担当者":0/"担当者":0,"追加":0/' \
  's/"担当者":1//' \
  's/"交代回数":0//' \
  's/"交代回数":1/"交代回数":1,"交代回数":1/'; do
  sed "$change" "$tmp/machine" > "$tmp/other"
  refine "$tmp/model" "$tmp/other" 2
done
printf '{' > "$tmp/other"
refine "$tmp/model" "$tmp/other" 2

# Two different concrete controls may have exactly the same visible fields.
# The second assignment brings us to c instead of a, so the third hits c's bug.
sed -e 's/"b":{"担当者":1}/"b":{"担当者":1},"c":{"担当者":0}/' \
    -e '/"from":"b","operation":"交代する"/s/"to":"a"/"to":"c"/' \
    -e '/"from":"b","operation":"交代する（取消）"/s/$/,/' \
    -e '/^  \]$/i\
    {"from":"c","operation":"交代する","to":"b","delta":{"交代回数":1}},\
    {"from":"c","operation":"交代する（取消）","to":"c","delta":{"交代回数":0}}
' "$tmp/machine" > "$tmp/alias"
refine "$tmp/model" "$tmp/alias" 0 '"initialStates":\["a","c"\]' '"transitions":6'
sed '/"from":"c","operation":"交代する"/s/"交代回数":1/"交代回数":2/' "$tmp/alias" > "$tmp/other"
refine "$tmp/model" "$tmp/other" 1 '"status":"不一致"' '"from":"c"' '"expected":3' '"actual":4' \
  '"steps":\["交代する","交代する","交代する"\]'
sed '/"from":"c","operation":"交代する"/d' "$tmp/alias" > "$tmp/other"
refine "$tmp/model" "$tmp/other" 2

# An inductive model can still disable an operation the table promises.
sed '/トランザクション/a\
    前提 担当者 = 0
' "$tmp/model" > "$tmp/guard"
refine "$tmp/guard" "$tmp/machine" 1 '"status":"不一致"' '"from":"b"' '"reason":"前提不成立"'
refine tests/models/terminal.j2l "$tmp/machine" 2

# Both committing and cancelling violate the precondition at b.
refine "$tmp/guard" "$tmp/machine" 1 '"additional":\[\{.*"operation":"交代する（取消）"'
# No secondary counterexample can start from a prefix that already diverged.
sed 's/"交代回数":1/"交代回数":2/g' "$tmp/machine" > "$tmp/other"
refine "$tmp/model" "$tmp/other" 1 '"from":"a"' '"expected":1' '"actual":2'
if grep -q '"additional"' "$tmp/out"; then
  cat "$tmp/out" >&2
  exit 1
fi
