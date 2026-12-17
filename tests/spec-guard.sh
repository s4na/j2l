#!/usr/bin/env bash
set -euo pipefail
guard="$PWD/scripts/spec-guard.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.name test
git config user.email test@example.invalid
mkdir tests
printf '保証\n  入金額 = 0\n' > prior.jpl
echo '{}' > map.names.json
echo 980 > tests/expected
echo 'exit 1' > run_test.sh
git add .
git commit -qm base
base=$(git rev-parse HEAD)
echo 'new' > new.jpl
git add .
git commit -qm addition
bash "$guard" "$base" HEAD
printf '前提\n  入金額 は 0以上\n保証\n  入金額 は 0以上\n' > prior.jpl
git rm -q run_test.sh
echo 0 > tests/expected
echo '[]' > map.names.json
git commit -qam changes
head=$(git rev-parse HEAD)
reject() {
  local status=0
  bash "$guard" "$base" HEAD "$@" > report || status=$?
  test "$status" = 1
}
reject
grep -Fq '+前提' report
grep -Fq -- '-  入金額 = 0' report
for path in prior.jpl run_test.sh tests/expected map.names.json; do grep -Fq "$path" report; done
review() {
  printf '[[{"id":1,"user":{"type":"%s","id":3},"author_association":"%s","commit_id":"%s","state":"APPROVED"}]]\n' "$1" "$2" "$3" > reviews
}
review Bot MEMBER "$head"
reject reviews
review User NONE "$head"
reject reviews
review User OWNER "$base"
reject reviews
review User COLLABORATOR "$head"
bash "$guard" "$base" HEAD reviews
jq '.[0] += [ (.[0][0] | .id=2 | .state="DISMISSED") ]' reviews > withdrawn
reject withdrawn
echo '[[]]' > empty
comment() {
  jq -n --arg sha "$1" --arg role "$2" --arg kind "$3" \
    '[[{id:1,author_association:$role,user:{type:$kind},body:("/approve-spec "+$sha)}]]' > comments
}
comment "$base" OWNER User
reject empty comments
comment "$head" COLLABORATOR User
reject empty comments
comment "$head" OWNER Bot
reject empty comments
comment "$head" OWNER User
bash "$guard" "$base" HEAD empty comments
jq '.[0] += [ (.[0][0] | .id=2 | .body |= sub("approve";"revoke")) ]' comments > revoked
reject empty revoked
