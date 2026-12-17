#!/usr/bin/env bash
# Run from the repository root after make build.
set -euo pipefail
dir=examples/purchase-story
plan="$dir/購入の再開.j2l"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin/j2l fmt -check "$plan"
bin/j2l lint "$plan"
lake env lean -DwarningAsError=true "$dir/PurchaseStory.lean"
bin/j2l story "$plan" "$dir/runs.json" | jq -e '
  .status == "実行確認" and .observed == 4 and .required == 4 and .missing == []' >/dev/null

check() {
  local status=0
  jq "$2" "$dir/runs.json" > "$tmp/trace"
  bin/j2l story "$plan" - < "$tmp/trace" > "$tmp/out" 2> "$tmp/err" || status=$?
  test "$status" = "$1"
  if [[ -n "$3" ]]; then
    jq -e "$3" "$tmp/out" >/dev/null
  else
    test ! -s "$tmp/out" && test -s "$tmp/err"
  fi
}

# Another success on the same path must not mask a violation or fill in a missing path.
check 1 '. + [.[3] | .after = {"committed":["d","e"],"shown":"e"}]' \
  '.observed == 4 and .status == "違反" and (.results[-1].completed | not)'
check 1 '.[2].after.shown = null' '.results[2].status == "違反"'
check 1 '.[1].after.shown = "other"' '.results[1].status == "違反"'
check 1 '.[3].before.committed = ["other"]' '.results[3].status == "違反"'
check 1 '.[0].before.shown = "a"' '.results[0].safe == false'
check 2 '.[3] = .[0]' '.status == "未確認" and .observed == 3 and (.missing | length == 1)'
check 2 '[]' '.status == "未確認" and .observed == 0'
check 2 'del(.[2].after.shown)' ''
check 2 '.[2].after.committed = [""]' ''
check 2 '.[0].after = {"committed":["　"],"shown":"　"}' ''
check 2 '.[0].after = {"committed":["a\uFFFD"],"shown":"a\uFFFD"}' ''
check 2 '.[2].path = "unknown"' ''
sed 's/経路「通常購入」/経路「　」/' "$plan" > "$tmp/blank"
if bin/j2l lint "$tmp/blank" >/dev/null 2>&1; then exit 1; fi
status=0
bin/j2l check "$plan" 2>"$tmp/err" || status=$?
test "$status" = 2
grep -q 'j2l story' "$tmp/err"
sed 's/保証 .*/保証 任意の文章/' "$plan" > "$tmp/invalid"
if bin/j2l lint "$tmp/invalid" >/dev/null 2>&1; then exit 1; fi
