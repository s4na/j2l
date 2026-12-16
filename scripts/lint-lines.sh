#!/usr/bin/env bash
set -eu
cd "$(git rev-parse --show-toplevel)"
files=$(mktemp)
trap 'rm -f "$files"' EXIT
git ls-files --cached --others --exclude-standard -z > "$files"

status=0
while IFS= read -r -d '' path; do
  # Tracked files may have been deleted locally. Never follow a symlink.
  [[ -f "$path" && ! -L "$path" ]] || continue
  # Count a final line even when it has no trailing newline.
  lines=$(LC_ALL=C awk 'END { print NR }' < "$path")
  if (( lines >= 1000 )); then
    printf '%s は %d 行です。各ファイルが 999 行以内になるように分割してください。\n' "$path" "$lines" >&2
    status=1
  fi
done < "$files"
exit "$status"
