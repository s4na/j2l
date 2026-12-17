#!/usr/bin/env bash
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Enabling the same widget twice changes the database only the first time.
cat > "$tmp/spec" <<'JSON'
{
  "bindings":{"id":"integer","actor":"string","path":"string"},
  "states":{"off":{"active":false},"on":{"active":true}},
  "operations":{"enable":{
    "request":{
      "method":"POST","path":{"ref":"path"},"actor":{"ref":"actor"},
      "query":{"object":{}},
      "headers":{"object":{"accept":{"const":"application/json"}}},
      "body":{"object":{"json":{"object":{"id":{"ref":"id"},"previous":{"ref":"before.active"}}}}}
    },
    "response":{
      "status":200,"headers":{"object":{}},
      "body":{"object":{"json":{"object":{
        "active":{"ref":"after.active"},
        "items":{"array":{"object":{"id":{"ref":"id"}},"optional":{"note":{"nullable":"string"}}}}
      }}}}
    },
    "transitions":{
      "off":{"to":"on","effects":{"events":1}},
      "on":{"to":"on","effects":{"events":0}}
    }
  }}
}
JSON
cat > "$tmp/trace" <<'JSON'
{
  "bindings":{"id":7,"actor":"reader","path":"/widget"},
  "exchanges":[
    {"operation":"enable","before":{"active":false},"after":{"active":true},"effects":{"events":1},
     "request":{"method":"POST","path":"/widget","actor":"reader","query":{},"headers":{"accept":"application/json"},
                "body":{"json":{"id":7,"previous":false}}},
     "response":{"status":200,"headers":{},"body":{"json":{"active":true,"items":[{"id":7},{"id":7,"note":null}]}}}}
    ,{"operation":"enable","before":{"active":true},"after":{"active":true},"effects":{"events":0},
     "request":{"method":"POST","path":"/widget","actor":"reader","query":{},"headers":{"accept":"application/json"},
                "body":{"json":{"id":7,"previous":true}}},
     "response":{"status":200,"headers":{},"body":{"json":{"active":true,"items":[{"id":7,"note":"ready"}]}}}}
  ]
}
JSON

expect_http() {
  local want=$1 spec=$2 trace=$3 status=0 field
  shift 3
  bin/j2l refine-http "$spec" "$trace" > "$tmp/out" 2> "$tmp/err" || status=$?
  if grep -Fq J2L_NO_LOG "$tmp/out" "$tmp/err"; then
    echo "refine-http emitted a private value" >&2
    exit 1
  fi
  if [[ $status != "$want" ]]; then
    echo "refine-http: expected exit $want, got $status ($*)" >&2
    cat "$tmp/out" "$tmp/err" >&2
    exit 1
  fi
  for field in "$@"; do
    if ! grep -Fq "$field" "$tmp/out"; then
      echo "refine-http: missing $field" >&2
      cat "$tmp/out" >&2
      exit 1
    fi
  done
}

mismatch() {
  local path
  path=$(printf '%s\n' "$2" | sed 's/\./","/g')
  sed "$3" "$tmp/trace" > "$tmp/changed"
  expect_http 1 "$tmp/spec" "$tmp/changed" '"status":"不一致"' '"operation":"enable"' \
    "\"reason\":\"$1\"" "\"path\":[\"$path\"]"
}

expect_http 0 "$tmp/spec" "$tmp/trace" '"status":"一致"' '"states":2' '"exchanges":2'
mismatch value request.method 's/"POST"/"PUT"/'
mismatch value request.path '/"request"/s|/widget|/other|'
mismatch value request.actor '/"request"/s/reader/J2L_NO_LOG/'
mismatch unexpected_key request.query.extra 's/"query":{}/"query":{"extra":"J2L_NO_LOG"}/'
mismatch value request.headers.accept 's|application/json|text/plain|'
mismatch value request.body.json.id '/"previous"/s/"id":7/"id":8/'
mismatch value request.body.json.previous 's/"previous":false/"previous":true/'
mismatch missing_key request.body.json 's/"json":{"id":7,"previous":false}//'
mismatch unexpected_key request.body.json.extra 's/"previous":false/"previous":false,"extra":"J2L_NO_LOG"/'
mismatch value response.status 's/"status":200/"status":202/'
mismatch unexpected_key response.headers.extra 's/"headers":{}/"headers":{"extra":"J2L_NO_LOG"}/'
mismatch value response.body.json.active '/"response"/s/"active":true/"active":false/'
mismatch type response.body.json.items 's/"items":\[.*\]/"items":{}/'
mismatch missing_key response.body.json.items.0.id 's/{"id":7}/{}/'
mismatch value response.body.json.items.1.id 's/"id":7,"note":null/"id":8,"note":null/'
mismatch unexpected_key response.body.json.items.1.extra 's/"note":null/"note":null,"extra":"J2L_NO_LOG"/'
mismatch type response.body.json.items.0.note 's/"note":"ready"/"note":42/'
mismatch value after.active 's/"after":{"active":true}/"after":{"active":false}/'
mismatch value effects.events 's/"events":0/"events":1/'

# Missing, repeated and unknown rows cannot establish full coverage.
for change in \
  '/,{"operation":/,/"response"/d' \
  's/false/true/g;s/"events":1/"events":0/' \
  's/"before":{"active":true}/"before":{"active":"J2L_NO_LOG"}/' \
  's/"operation":"enable"/"operation":"J2L_NO_LOG"/' \
  's/"note":null/"note":"J2L_NO_LOG","note":null/'; do
  sed "$change" "$tmp/trace" > "$tmp/changed"
  expect_http 2 "$tmp/spec" "$tmp/changed"
done

# Invalid schemas must fail even when the relevant optional field is absent.
for change in \
  's/"nullable":"string"/"nullable":"unknown"/' \
  's/"optional":{/"optional":{"absent":{"ref":"missing"},/' \
  's/"optional":{"note"/"optional":{"id"/' \
  's/"note":{/"note":"string","note":{/' \
  's/"status":200/"status":204/' \
  's/"accept"/"Accept"/' \
  's|{"const":"application/json"}|{"ref":"id"}|' \
  's/"off":{"active":false}/"off":{"active":true}/' \
  's/"to":"on"/"to":"missing"/' \
  '/"off":{"to"/d'; do
  sed "$change" "$tmp/spec" > "$tmp/changed"
  expect_http 2 "$tmp/changed" "$tmp/trace"
done
# A 204 needs an absent body. JSON null is still a body.
sed 's/"status":200/"status":204/; /"body":{"object":{"json":{"object":{$/,/^      }}}}/c\
      "body":{"object":{}}
' "$tmp/spec" > "$tmp/empty"
sed 's/"status":200/"status":204/; /"response"/s/"body":.*/"body":{}}}/' "$tmp/trace" > "$tmp/no-content"
expect_http 0 "$tmp/empty" "$tmp/no-content"
sed '/"response"/s/"body":{}/"body":{"json":null}/' "$tmp/no-content" > "$tmp/changed"
expect_http 1 "$tmp/empty" "$tmp/changed" '"path":["response","body","json"]' '"reason":"unexpected_key"'

printf '{"bad":"J2L_NO_LOG",' > "$tmp/changed"
expect_http 2 "$tmp/spec" "$tmp/changed"
expect_http 2 "$tmp/changed" "$tmp/trace"

# Observe the same already-enabled widget three more times. Only the last
# additional response changes in the negative control.
sed -n '/"events":0/,/"response"/p' "$tmp/trace" > "$tmp/repeat"
{
  sed '$d' "$tmp/trace"
  printf ', "observations":[\n'
  sed '1s/,//' "$tmp/repeat"
  cat "$tmp/repeat"
  sed 's/"ready"/"again"/' "$tmp/repeat"
  printf ']}\n'
} > "$tmp/observed"
expect_http 0 "$tmp/spec" "$tmp/observed" '"status":"一致"' '"exchanges":2' '"observations":3'
sed 's/"again"/"again","extra":"J2L_NO_LOG"/' "$tmp/observed" > "$tmp/changed"
expect_http 1 "$tmp/spec" "$tmp/changed" '"status":"不一致"' '"operation":"enable"' \
  '"path":["response","body","json","items","0","extra"]' '"reason":"unexpected_key"'
sed '1s/{/{"observations":{},/' "$tmp/trace" > "$tmp/changed"
expect_http 2 "$tmp/spec" "$tmp/changed"

# Additional observations cannot supply a missing row in the coverage table.
sed '/"exchanges"/,/"observations"/{
  /"events":0/,/"response"/d
}' "$tmp/observed" > "$tmp/changed"
expect_http 2 "$tmp/spec" "$tmp/changed"
