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
bin/jpl verify systems/投稿の公開範囲.jpl "$backend"
bin/jpl expand examples/framework/model.json > "$tmp/sales.jpl"
bin/jpl verify "$tmp/sales.jpl" "$backend"
bin/jpl verify systems/再試行.jpl "$backend"
bin/jpl verify tests/models/operators.jpl "$backend"

# Independently check the generated model. A failure before the backend
# actually reports a violation (e.g. a missing dependency) must fail CI.
counterexample() {
  local file=$1
  shift
  local status=0
  bin/jpl check "$file" >"$tmp/native" 2>&1 || status=$?
  test "$status" = 1
  grep -F '反例あり' "$tmp/native"
  bin/jpl quint "$file" > "$tmp/jpl.qnt"
  status=0
  (cd "$tmp" && quint verify jpl.qnt --backend "$backend" --invariant safe \
     --max-steps 10 --verbosity 1 "$@") >"$tmp/result" 2>&1 || status=$?
  cat "$tmp/result"
  test "$status" = 1
  grep -Fq '[violation]' "$tmp/result"
}

counterexample tests/models/race.jpl
sed 's/更新 共有相手が読める = 一般の人が読める/更新 共有相手が読める = 共有相手が読める/' systems/投稿の公開範囲.jpl > "$tmp/leak.jpl"
counterexample "$tmp/leak.jpl"
sed 's/ロールバック後 在庫 = 変更前.在庫/ロールバック後 在庫 = 変更前.在庫 + 1/' systems/販売.jpl > "$tmp/bad.jpl"
counterexample "$tmp/bad.jpl"
if [ "$backend" != apalache ]; then
  sed 's/更新 応答済 = 1/更新 応答済 = 0/' systems/再試行.jpl > "$tmp/loop.jpl"
  counterexample "$tmp/loop.jpl" --temporal progress
  counterexample tests/models/terminal.jpl --temporal progress
fi
