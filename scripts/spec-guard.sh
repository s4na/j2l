#!/usr/bin/env bash
# Compare git objects only. Never execute or source files from the PR.
set -euo pipefail
if (( $# < 2 || $# > 4 )); then
  echo '使い方  bash scripts/spec-guard.sh BASE HEAD [レビューのJSON [コメントのJSON]]' >&2
  exit 2
fi
base=$(git rev-parse --verify --end-of-options "$1^{commit}")
head=$(git rev-parse --verify --end-of-options "$2^{commit}")
start=$(git merge-base "$base" "$head")
paths=$(mktemp)
trap 'rm -f "$paths"' EXIT
# A rename removes an existing check. Include type changes such as symlinks.
git diff --no-renames --no-ext-diff --name-only -z --diff-filter=MDT "$start" "$head" -- >"$paths"
review=0
while IFS= read -r -d '' file; do
  case "$file" in
    *.jpl|*.jpllib) reason='保証、前提、操作または入力範囲の変更' ;;
    *.names.json) reason='名前の対応変更' ;;
    *.json|*.golden|*.expected|requirements/*|independent/*|.agents/skills/jpl-independent/*) reason='期待値、要件または検査設定の変更' ;;
    *.md) continue ;;
    tests/*|*_test.*|*.test.*|*.spec.*|test.sh|*/test.sh) reason='テストの変更' ;;
    .github/workflows/*|scripts/*|Makefile|Japanese2Lean/*|Main.lean|kernel/*|framework/*|profiles/*|cmd/jpl/*|adapters/goimpl/*|adapters/typescript/*)
      reason='検証処理の変更' ;;
    *) continue ;;
  esac
  printf '要確認  %s  %q\n' "$reason" "$file"
  if [[ "$file" = *.jpl || "$file" = *.jpllib ]]; then
    # Show the actual lines to reviewers without interpreting them as workflow commands.
    git --literal-pathspecs diff --no-ext-diff --no-textconv --no-renames --unified=0 "$start" "$head" -- "$file" |
      LC_ALL=C awk '/^[-+]/ && !/^(---|[+][+][+]) / { print "    | " $0 }'
  fi
  review=1
done <"$paths"
if [[ $review == 0 ]]; then echo '既存の検証条件に変更なし'; exit 0; fi
# gh api --paginate --slurp returns an array of pages in chronological order.
# Ignore comments but honor withdrawals and subsequent requests for changes.
if (( $# >= 3 )) && jq -e --arg sha "$head" '
  [ .[][] | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED") ]
  | group_by(.user.id) | map(max_by(.id))
  | any(.state == "APPROVED" and .commit_id == $sha and .user.type == "User"
        and (.author_association == "OWNER" or .author_association == "MEMBER" or .author_association == "COLLABORATOR"))
' "$3" >/dev/null; then
  echo "承認済み  $head"
  exit 0
fi
if (( $# == 4 )) && jq -e --arg sha "$head" '
  [ .[][] | select(.author_association=="OWNER" and .user.type=="User")
    | select(.body==("/approve-spec " + $sha) or .body==("/revoke-spec " + $sha)) ]
  | max_by(.id) | .body==("/approve-spec " + $sha)
' "$4" >/dev/null; then
  echo "オーナーが承認済み  $head"
  exit 0
fi
echo "保証の弱体化や検査漏れがないか確認し、$head を承認してください。"
exit 1
