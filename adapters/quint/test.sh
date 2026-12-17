#!/usr/bin/env bash
# Run from the repository root after make build and npm ci in adapters/quint.
set -eu
backend=${1:?specify tlc, apalache or veil}
case "$backend" in tlc|apalache|veil) ;; *) exit 2 ;; esac
root=$PWD
export PATH="$root/adapters/quint/node_modules/.bin:$PATH" NO_COLOR=1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Exercise the user-facing path, including Lean and the selected backend.
bin/j2l verify examples/systems/投稿の公開範囲.j2l "$backend"
bin/j2l expand examples/framework/model.json > "$tmp/sales.j2l"
bin/j2l verify "$tmp/sales.j2l" "$backend"
bin/j2l verify examples/systems/再試行.j2l "$backend"
bin/j2l verify tests/models/operators.j2l "$backend"

# Independently check the generated model. A failure before the backend
# actually reports a violation (e.g. a missing dependency) must fail CI.
counterexample() {
  local file=$1
  shift
  local status=0
  bin/j2l check "$file" >"$tmp/native" 2>&1 || status=$?
  test "$status" = 1
  grep -F '反例あり' "$tmp/native"
  bin/j2l quint "$file" > "$tmp/j2l.qnt"
  status=0
  (cd "$tmp" && quint verify j2l.qnt --backend "$backend" --invariant safe \
     --max-steps 10 --verbosity 1 "$@") >"$tmp/result" 2>&1 || status=$?
  cat "$tmp/result"
  test "$status" = 1
  grep -Fq '[violation]' "$tmp/result"
}

counterexample tests/models/race.j2l
sed 's/更新 共有相手が読める = 一般の人が読める/更新 共有相手が読める = 共有相手が読める/' examples/systems/投稿の公開範囲.j2l > "$tmp/leak.j2l"
counterexample "$tmp/leak.j2l"
sed 's/ロールバック後 在庫 = 変更前.在庫/ロールバック後 在庫 = 変更前.在庫 + 1/' examples/systems/販売.j2l > "$tmp/bad.j2l"
counterexample "$tmp/bad.j2l"
if [ "$backend" != apalache ]; then
  sed 's/更新 応答済 = 1/更新 応答済 = 0/' examples/systems/再試行.j2l > "$tmp/loop.j2l"
  counterexample "$tmp/loop.j2l" --temporal progress
  counterexample tests/models/terminal.j2l --temporal progress
fi
