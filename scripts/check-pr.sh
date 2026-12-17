#!/usr/bin/env bash
# Run the trusted copy from the default branch, never a script from the PR.
set -euo pipefail
if [[ $# != 1 || ! $1 =~ ^[1-9][0-9]*$ ]]; then
  echo '使い方  bash scripts/check-pr.sh PR番号' >&2
  exit 2
fi
repo=s4na/japanese2lean
api="repos/$repo"
pr=$1
info=$(gh api "$api/pulls/$pr")
base=$(jq -er 'select(.state=="open" and .base.ref=="main") | .base.sha' <<<"$info")
head=$(jq -er '.head.sha' <<<"$info")
[[ $base =~ ^[a-f0-9]{40}$ && $head =~ ^[a-f0-9]{40}$ ]]
echo "PR #$pr  main=$base  HEAD=$head"

publish() {
  gh api --method POST "$api/statuses/$head" -f context=spec-guard -f state="$1" \
    -f description="$2" -f target_url="https://github.com/$repo/pull/$pr/files" --silent
}
publish pending '仕様変更をローカルで確認中'
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
git fetch --no-tags "https://github.com/$repo.git" main "refs/pull/$pr/head"
git cat-file -e "$head^{commit}"
git show "$base:scripts/spec-guard.sh" > "$tmp/guard"
gh api --paginate --slurp "$api/pulls/$pr/reviews" > "$tmp/reviews"
gh api --paginate --slurp "$api/issues/$pr/comments" > "$tmp/comments"

# A PR author cannot approve their own review on GitHub. The repository owner
# may instead explicitly sign off on this exact commit in a PR comment.
result=0
bash "$tmp/guard" "$base" "$head" "$tmp/reviews" "$tmp/comments" || result=$?
gh api "$api/pulls/$pr" | jq -e --arg b "$base" --arg h "$head" \
  '.state=="open" and .base.ref=="main" and .base.sha==$b and .head.sha==$h' >/dev/null
case "$result" in
  0) publish success '仕様変更なし、またはこのコミットを承認済み' ;;
  1) publish failure '既存の検証条件に変更あり。対象コミットの承認が必要です' ;;
  *) publish error '仕様変更の判定に失敗しました' ;;
esac
exit "$result"
