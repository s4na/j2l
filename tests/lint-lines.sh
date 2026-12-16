#!/usr/bin/env bash
set -eu
script="$PWD/scripts/lint-lines.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
mkdir .github
printf 'ignored\n' > .gitignore
awk 'BEGIN { for (i = 0; i < 999; i++) print "x" }' > '.github/長い ファイル'
git add .gitignore '.github/長い ファイル'
cp '.github/長い ファイル' ignored
printf 'x\n' >> ignored
bash "$script"

# The tracked file ends without a newline. The untracked file ends with one.
printf 'x' >> '.github/長い ファイル'
cp ignored 'new.lock'
check_failure() {
  local status=0
  bash "$script" 2> report || status=$?
  test "$status" = 1
  grep -Fq ".github/長い ファイル は $1 行" report
  grep -Fq 'new.lock は 1000 行' report
  test "$(wc -l < report)" -eq 2
}
check_failure 1000
printf '\nx\n' >> '.github/長い ファイル'
check_failure 1001
