#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

verdict() {
  local file=$1 code=$2 label=$3 status=0
  bin/jpl check "$file" > "$tmp/out" || status=$?
  if [[ $status != "$code" || $(head -n 1 "$tmp/out") != *"　$label" ]] ||
      { [[ $code != 0 ]] && grep -Fq '証明済み' "$tmp/out"; }; then
    echo "expected $label (exit $code)" >&2
    cat "$file" "$tmp/out" >&2
    exit 1
  fi
}

# The only counterexample for 20000 is 10000. It is absent from the
# generated samples until we explicitly include it as the lower bound.
cat > "$tmp/odd" <<'SPEC'
仕様「二人分の料金」

  入力
    一人分 は 0以上の整数

  保証
    一人分 + 一人分 は 20001と異なる
SPEC
sed 's/20001/20000/' "$tmp/odd" > "$tmp/even"
sed 's/0以上の整数/10000以上の整数/' "$tmp/even" > "$tmp/witness"
verdict "$tmp/odd" 0 証明済み
verdict "$tmp/even" 1 未証明
verdict "$tmp/witness" 1 反例あり
grep -Fq '一人分 = 10000' "$tmp/out"

# Check the disjunction independently by counting the satisfied conditions.
cat > "$tmp/read" <<'SPEC'
仕様「公開した投稿と共有した投稿の閲覧」

  入力
    公開中 は 真偽値
    共有相手 は 真偽値

  操作
    閲覧可 = もし 公開中 または 共有相手 なら 1 それ以外 0
    公開による許可 = もし 公開中 なら 1 それ以外 0
    共有による許可 = もし 共有相手 なら 1 それ以外 0
    期待値 = もし 公開による許可 + 共有による許可 は 1以上 なら 1 それ以外 0

  保証
    閲覧可 = 期待値
SPEC
sed 's/または/かつ/' "$tmp/read" > "$tmp/both"
sed '/^  操作/i\
  前提\
    公開中 または 共有相手\
    否定 公開中\
    否定 共有相手\

' "$tmp/read" > "$tmp/impossible"
verdict "$tmp/read" 0 証明済み
verdict "$tmp/both" 1 反例あり
grep -Eq '公開中 = (偽、共有相手 = 真|真、共有相手 = 偽)、閲覧可 = 0.*期待値 = 1' "$tmp/out"
verdict "$tmp/impossible" 1 前提矛盾

# Binary64 would round 2^53 + 1 back to 2^53.
# A simultaneous update must also read the old balance on the second line.
cat > "$tmp/model" <<'SPEC'
システム「入金前の残高を記録する」
  初期 残高 = 9007199254740992
  初期 入金前 = 0
  不変 残高 は 0以上

  操作「入金」
    前提 入金前 = 0
    更新 残高 = 残高 + 1
    更新 入金前 = 残高
    確定後 入金前 = 変更前.残高
SPEC
cat > "$tmp/trace" <<'JSON'
{"initial":{"残高":9007199254740992,"入金前":0},"steps":[
  {"operation":"入金","after":{"残高":9007199254740993,"入金前":9007199254740992}}
]}
JSON
bin/jpl replay "$tmp/model" "$tmp/trace" > "$tmp/out"
grep -Fq '"status":"一致"' "$tmp/out"
sed 's/9007199254740993/9007199254740992/' "$tmp/trace" > "$tmp/rounded"
status=0
bin/jpl replay "$tmp/model" "$tmp/rounded" > "$tmp/out" || status=$?
test "$status" = 1
grep -Fq '"field":"残高"' "$tmp/out"
grep -Eq '"expected":9007199254740993[,}]' "$tmp/out"
grep -Eq '"actual":9007199254740992[,}]' "$tmp/out"

# The model violates its own postcondition. Matching measurements must
# not turn this into either a successful replay or an application defect.
sed 's/確定後 入金前 = 変更前[.]残高/確定後 入金前 = 残高/' "$tmp/model" > "$tmp/invalid"
status=0
bin/jpl replay "$tmp/invalid" "$tmp/trace" > "$tmp/out" 2> "$tmp/err" || status=$?
test "$status" = 2
test ! -s "$tmp/out"
grep -Fq '入金前 = 残高' "$tmp/err"

# Mutate the actual evaluator, keeping its declarative meaning and proofs.
# A parse error, missing import or incidental nonzero exit is not a detection.
proof_must_break() {
  local normal=$1 changed=$2 goal=$3 status=0
  if cmp -s "$normal" "$changed"; then echo "mutation not applied" >&2; exit 1; fi
  lake env lean "$normal" > "$tmp/control"
  lake env lean "$changed" > "$tmp/broken" 2>&1 || status=$?
  if [[ $status != 1 ]] || ! grep -Fq 'error: unsolved goals' "$tmp/broken" ||
      ! grep -Fq "$goal" "$tmp/broken" || grep 'error:' "$tmp/broken" | grep -Fv 'unsolved goals'; then
    cat "$tmp/broken" >&2
    exit 1
  fi
}

# Put the two definitions in one temporary module so the theorem sees the
# changed evaluator, rather than importing the original compiled module.
cat Japanese2Lean/Model.lean > "$tmp/Logic.lean"
sed '/^import Japanese2Lean.Model$/d' Japanese2Lean/Semantics.lean >> "$tmp/Logic.lean"
sed '/[.]either a b => eval/s/||/\&\&/' "$tmp/Logic.lean" > "$tmp/And.lean"
proof_must_break "$tmp/Logic.lean" "$tmp/And.lean" 'case either'

sed 's/if after = o.after then runSteps/if after ≠ o.after then runSteps/' \
  Japanese2Lean/Replay.lean > "$tmp/Reverse.lean"
proof_must_break Japanese2Lean/Replay.lean "$tmp/Reverse.lean" 'Follows'
