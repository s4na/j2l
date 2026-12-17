#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

expect_failure() {
  local status=0 expected=$1
  shift
  bin/j2l audit "$@" --json > "$tmp/report" 2> "$tmp/diagnostic" || status=$?
  test "$status" = "$expected"
  if [[ $status == 1 ]]; then
    grep -Eq '"status":"(違反|未確認)"' "$tmp/report"
  fi
}
bin/j2l profiles > "$tmp/profiles"
grep -Fq 'std:sql' "$tmp/profiles"
bin/j2l profiles std:sql > "$tmp/plan.json"
bin/j2l audit "$tmp/plan.json" --events examples/profiles/sql.json --json > "$tmp/custom"
bin/j2l audit std:sql --events examples/profiles/sql.json --json > "$tmp/builtin"
cmp "$tmp/custom" "$tmp/builtin"
expect_failure 2 std:unknown
expect_failure 2 std:sql --terraform examples/framework/plan.json
expect_failure 2 std:sql --events - <<'JSON'
[{"operation":"lookup","bound":false,"bound":true}]
JSON
bin/j2l audit std:response --require 一覧 --require 詳細 --events examples/profiles/response.json
expect_failure 1 std:response --require 編集 --events examples/profiles/response.json
grep -Fq '"status":"未確認"' "$tmp/report"

# Change the source inventory without changing the recorded operations.
(
  cd "$tmp"
  printf 'package app\nfunc Show() {}\n' > view.go
  printf '[{"operation":"view.go#Show","expected":"note","displayed":"note","children":0}]' > rows.json
)
bin=$PWD/bin/j2l
(
  cd "$tmp"
  "$bin" audit std:text --source view.go --events rows.json
  printf 'func Added() {}\n' >> view.go
  status=0
  "$bin" audit std:text --source view.go --events rows.json > coverage || status=$?
  test "$status" = 1
  grep -F '未確認' coverage | grep -Fq 'view.go#Added'
)
expect_failure 1 std:text --events - <<'JSON'
[{"operation":"表示","expected":"note","displayed":"private-value","children":0}]
JSON
if grep -Fq 'private-value' "$tmp/report"; then exit 1; fi

bin/j2l audit std:security --events examples/profiles/security.json
# A consistent but unregistered statement must fail even when both samples match.
sed 's/"shape":"order-by-id"/"shape":"different"/g' examples/profiles/security.json > "$tmp/changed"
expect_failure 1 std:security --events "$tmp/changed"
jq -e '.counts["違反"] == 2 and .counts["未確認"] == null' "$tmp/report"
jq 'map(select(.operation != "応答"))' examples/profiles/security.json > "$tmp/missing"
expect_failure 1 std:security --events "$tmp/missing"
jq -e '.results | any(.operation == "応答" and .status == "未確認")' "$tmp/report"

# A missing comparison must not hide a separate violation in the same audit.
jq 'map(select(.sample != "B")) | (.[] | select(.operation == "応答")).authenticated = false' examples/profiles/security.json > "$tmp/mixed"
expect_failure 1 std:security --events "$tmp/mixed"
jq -e '
  .counts["違反"] == 1 and .counts["未確認"] == 1 and
  any(.results[]; .property == "SQL.文の一致" and .status == "未確認" and .row == 1) and
  any(.results[]; .property == "Web.保護対象の操作" and .status == "違反" and .row == 2)
' "$tmp/report"

bin/j2l audit std:rails --events examples/profiles/rails.json
jq 'map(select(.operation == "更新"))' examples/profiles/rails.json > "$tmp/update-only"
expect_failure 1 std:rails --events "$tmp/update-only"
jq -e '.counts["違反"] == null and any(.results[]; .operation == "一覧" and .status == "未確認")' "$tmp/report"

# Only accepted suggestions should lead to example commands.
printf '返金できる。失敗時は変更を残さない。\n' > "$tmp/requirements"
printf '不明\nはい\nn\n保留\n' | bin/j2l discover --ask "$tmp/requirements" > "$tmp/choices"
grep -Fq '取引.返金上限' "$tmp/choices"
grep -Fq 'bin/j2l audit std:refund --events examples/profiles/refund.json' "$tmp/choices"
test "$(grep -c 'bin/j2l audit' "$tmp/choices")" = 1
grep -Fq '保留しました' "$tmp/choices"
status=0
bin/j2l discover --ask "$tmp/requirements" </dev/null > "$tmp/choices" 2>&1 || status=$?
test "$status" = 2
bin/j2l discover - < independent/requirements.md > "$tmp/suggestions"
grep -Fq 'std:checkout' "$tmp/suggestions"
grep -Fq 'std:renewal' "$tmp/suggestions"

# Keep all matching lines, even when the interactive prompt is deduplicated.
printf 'ログインとログアウト\n\nセッション\n' | bin/j2l discover --json - |
  jq -e '[.[] | select(.profile=="std:session") | [.line,.word]] == [[1,"ログイン"],[3,"セッション"]]'
echo '明日は晴れる。' | bin/j2l discover --json - | jq -e '. == []'

printf 'ログイン\nセッション\n返金\n' > "$tmp/source"
printf 'y\nn\n?\n' | bin/j2l discover --ask --save "$tmp/answers" "$tmp/source" >/dev/null
jq -e '(.sourceSHA256 | length)==64 and
  ([.decisions[].answer]|unique|sort) == (["はい","いいえ","保留"]|sort) and
  ([.decisions[]|select(.profile=="std:session")|.line] == [1,2])' "$tmp/answers"
cp "$tmp/answers" "$tmp/before"
if printf 'y\ny\ny\n' | bin/j2l discover --ask --save "$tmp/answers" "$tmp/source" >/dev/null 2>&1; then exit 1; fi
cmp "$tmp/answers" "$tmp/before"
if bin/j2l discover --ask --save "$tmp/partial" "$tmp/source" </dev/null >/dev/null 2>&1; then exit 1; fi
test ! -e "$tmp/partial"
