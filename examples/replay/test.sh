#!/usr/bin/env bash
# Run from the repository root after building j2l and installing the adapters.
set -eu
export PATH="$PWD/adapters/quint/node_modules/.bin:$PATH" NO_COLOR=1
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT
bin/j2l expand examples/framework/model.json > "$tmp/input.j2l"
bin/j2l check "$tmp/input.j2l"
bin/j2l quint "$tmp/input.j2l" > "$tmp/j2l.qnt"
(
  cd "$tmp"
  set -o pipefail
  quint verify j2l.qnt --backend tlc --invariant safe --verbosity 1 | tee result
  grep -Fq '[ok] No violation found' result
  quint run j2l.qnt --backend typescript --mbt --invariant safe --seed 42 \
    --max-steps 80 --out-itf trace.json --verbosity 1
)
go build -o "$tmp/shop" ./examples/demo-go-app
REPLAY_DIR="$tmp" go test -tags quint -count=1 -v ./examples/replay
(cd examples/demo-rails-app && bundle exec ruby sql_bindings_test.rb)
(cd examples/demo-rails-app && bundle exec ruby records_test.rb)
