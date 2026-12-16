#!/usr/bin/env bash
# Run from the repository root after building jpl and installing the adapters.
set -eu
export PATH="$PWD/adapters/quint/node_modules/.bin:$PATH" NO_COLOR=1
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT
bin/jpl expand examples/framework/model.json > "$tmp/input.jpl"
bin/jpl check "$tmp/input.jpl"
bin/jpl quint "$tmp/input.jpl" > "$tmp/jpl.qnt"
(
  cd "$tmp"
  set -o pipefail
  quint verify jpl.qnt --backend tlc --invariant safe --verbosity 1 | tee result
  grep -Fq '[ok] No violation found' result
  quint run jpl.qnt --backend typescript --mbt --invariant safe --seed 42 \
    --max-steps 80 --out-itf trace.json --verbosity 1
)
go build -o "$tmp/shop" ./tests/demo-go-app
REPLAY_DIR="$tmp" go test -tags quint -count=1 -v ./tests/replay
(cd tests/demo-rails-app && bundle exec ruby sql_bindings_test.rb)
(cd tests/demo-rails-app && bundle exec ruby records_test.rb)
