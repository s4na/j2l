#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
model=examples/systems/再試行.j2l
cat > "$tmp/trace" <<'JSON'
{"initial":{"注文数":0,"応答済":0},"steps":[
  {"operation":"通常購入","after":{"注文数":1,"応答済":1}},
  {"operation":"同じIDで再送","after":{"注文数":1,"応答済":1}},
  {"operation":"同じIDで再送","after":{"注文数":1,"応答済":1}}]}
JSON
bin/j2l assess "$model" "$tmp/trace" | jq -e '
  .induction == "証明済み" and .model.matched == 2 and .model.transitions == 4 and
  (.model.unobserved | length == 2) and any(.model.warnings[]; startswith("循環")) and
  (.assessment | .detected == 4 and .equivalent == 3 and .survived == 3 and .percent == 57 and
    .cover == [6,5] and any(.properties[]; .line == 6 and .unique == 2) and
    any(.mutations[]; .status == "未検出" and .difference.original == [1,1] and
      .difference.mutated == [1,0] and .difference.steps == ["通常購入"]))' >/dev/null

# An immediate response is stronger than eventual delivery.
sed '/操作「同じIDで再送」/i\    確定後 応答済 = 1' "$model" > "$tmp/strong"
bin/j2l assess "$tmp/strong" | jq -e '.model.matched == null and .assessment.detected == 5' >/dev/null
bin/j2l assess examples/systems/販売.j2l | jq -e '
  any(.assessment.mutations[]; .lines == [13] and .status == "検出") and
  any(.assessment.mutations[]; .complete == false and .status == "検出")' >/dev/null

cat > "$tmp/bounded" <<'SPEC'
システム「上限」
  初期 個数 = 0
  不変 個数 は 0以上
  不変 個数 = 2 ならば 個数 は 1以上

  操作「追加」
    前提 個数 は 1以上
    更新 個数 = 個数 + 1
SPEC
# Inverting the guard enables a single increment, then stops.
bin/j2l assess "$tmp/bounded" | jq -e '
  (.model.warnings | length == 3) and .assessment.survived == 1' >/dev/null
sed 's/前提 個数 は 1以上/前提 個数 は 0未満/' "$tmp/bounded" > "$tmp/unbounded"
bin/j2l assess "$tmp/unbounded" | jq -e '
  .assessment | .unknown == 1 and .survived == 0 and .percent == null' >/dev/null

reject() {
  local code=$1 status=0
  shift
  bin/j2l assess "$@" > "$tmp/out" 2> "$tmp/err" || status=$?
  test "$status" = "$code" && test ! -s "$tmp/out" && test -s "$tmp/err" || exit 1
}
reject 1 tests/models/terminal.j2l
sed 's/"応答済":1/"応答済":0/g' "$tmp/trace" > "$tmp/mismatch"
reject 1 "$model" "$tmp/mismatch"
echo '{"initial":0,"initial":1}' > "$tmp/invalid"
reject 2 "$model" "$tmp/invalid"
