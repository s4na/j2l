#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

replay() {
  local want=$1 trace=$2 status=0
  shift 2
  printf '%s\n' "$trace" > "$tmp/trace.json"
  bin/j2l replay examples/systems/販売.j2l "$tmp/trace.json" > "$tmp/out" 2> "$tmp/err" || status=$?
  if [[ $status != "$want" ]]; then
    echo "replay: expected exit $want, got $status" >&2
    cat "$tmp/trace.json" "$tmp/out" "$tmp/err" >&2
    exit 1
  fi
  if [[ $want == 2 ]]; then
    test ! -s "$tmp/out"
    test -s "$tmp/err"
    return
  fi
  for field in "$@"; do
    if ! grep -Eq "$field"'[,}]' "$tmp/out"; then
      echo "replay: missing $field" >&2
      cat "$tmp/trace.json" "$tmp/out" >&2
      exit 1
    fi
  done
}

start='{"在庫":3,"販売済":0}'
sold='{"在庫":2,"販売済":1}'
buy='{"operation":"購入","after":'"$sold"'}'
cancel='{"operation":"キャンセル","after":'"$start"'}'
rollback='{"operation":"購入（取消）","after":'"$sold"'}'
wrong='{"operation":"購入","after":{"在庫":3,"販売済":2}}'

trace() {
  printf '{"initial":%s,"steps":[%s]}' "$1" "$2"
}

replay 0 "$(trace "$start" "$buy,$rollback,$cancel")" '"status":"一致"' '"steps":3'
replay 1 "$(trace "$sold" "$buy")" '"status":"不一致"' '"step":0' '"operation":"初期"'
replay 1 "$(trace "$start" "$rollback")" '"status":"不一致"' '"step":1' '"operation":"購入（取消）"'
replay 1 "$(trace "$start" "$cancel")" '"status":"不一致"' '"step":1' '"operation":"キャンセル"' '"reason":"前提不成立"'
replay 1 "$(trace "$start" "$buy,$wrong,$wrong")" '"status":"不一致"' '"step":2' \
  '"operation":"購入"' '"field":"在庫"' '"expected":1' '"actual":3'

# Even after an earlier mismatch, invalid evidence must not count as a detection.
replay 2 "$(trace "$start" "")"
replay 2 "{"
replay 2 "$(trace '{"在庫":3,"在庫":3,"販売済":0}' "$buy")"
replay 2 "$(trace "$start" '{"operation":"不明","after":{"在庫":3,"販売済":0}}')"
for after in '{"在庫":2}' '{"在庫":2,"販売済":1,"追加":0}' '{"在庫":"2","販売済":1}'; do
  bad='{"operation":"購入","after":'"$after"'}'
  replay 2 "$(trace "$start" "$wrong,$bad")"
done
