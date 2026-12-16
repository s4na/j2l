#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd -P)
revision=be11c24c7621022ac70117f7708b19b41b7a9020
sha256=eb676c926363223a73d4faef60a28f9bdf325bca023eba670b919aa123385192
tmp=$(mktemp -d "${TMPDIR:-/tmp}/jpl-fizzy.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
tmp=$(cd "$tmp" && pwd -P)

cd "$root"
lake build fizzy_associations
for model in cards contents edit sharing; do
  "$root/bin/jpl" check "tests/fizzy/$model.jpl"
done
"$root/bin/jpl" induct tests/fizzy/history.jpl
"$root/bin/jpl" explore tests/fizzy/cards.jpl > "$tmp/traces.json"
test -s "$tmp/traces.json"

# Resolve mise's Ruby before entering the external project. Never inherit a
# database URL, credentials, Ruby options or Bundler settings from the host.
ruby_dir=$(dirname "$(command -v ruby)")
lean_bin=$(lean --print-prefix)/bin
mkdir "$tmp/home" "$tmp/work"
environment=(
  PATH="$ruby_dir:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  HOME="$tmp/home" TMPDIR="$tmp/work" LANG=en_US.UTF-8
  GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
  BUNDLE_PATH="$tmp/gems" BUNDLE_FROZEN=true BUNDLE_VERSION=system
  BUNDLE_WITHOUT=development BUNDLE_IGNORE_CONFIG=1
  RAILS_ENV=test SAAS=false DATABASE_ADAPTER=sqlite
  PARALLEL_WORKERS=1 CI_PROGRESS_BAR=false DISABLE_BOOTSNAP=1
)
if [[ -x /opt/homebrew/opt/mysql-client/bin/mysql_config ]]; then
  environment+=(
    BUNDLE_BUILD__MYSQL2="--with-mysql-config=/opt/homebrew/opt/mysql-client/bin/mysql_config --with-ldflags=-L/opt/homebrew/opt/zstd/lib --with-openssl-dir=/opt/homebrew/opt/openssl@3"
  )
fi
isolated() {
  env -i "${environment[@]}" "$@"
}

cd "$tmp"
isolated curl -q --fail --silent --show-error --retry 3 --output fizzy.tar.gz \
  "https://codeload.github.com/basecamp/fizzy/tar.gz/$revision"
printf '%s  fizzy.tar.gz\n' "$sha256" | isolated shasum -a 256 -c -
isolated tar -xzf fizzy.tar.gz
cd "fizzy-$revision"

for dir in models controllers; do
  isolated "$root/bin/jpl" inventory "app/$dir" > "$tmp/$dir"
  awk -v dir="$dir" '
    /#/ && !/#\?$/ { methods++ }
    END {
      printf "Fizzy app/%s: %d methods, %d inventory entries\n", dir, methods, NR
      if (!methods) exit 1
    }
  ' "$tmp/$dir"
done

grep -Fxq 'app/controllers/boards_controller.rb#BoardsController#index' "$tmp/controllers"
grep -Fxq 'app/models/card/closeable.rb#Card::Closeable#close' "$tmp/models"
grep -Fxq 'app/models/card/closeable.rb#Card::Closeable#reopen' "$tmp/models"

# Bundler can fetch Rails' entire history for a pinned commit on main.
# Use only the revision in this archive's verified lockfile.
rails_rev=$(awk '/remote: https:\/\/github.com\/rails\/rails.git$/ { getline; print $2 }' Gemfile.lock)
[[ $rails_rev =~ ^[0-9a-f]{40}$ ]]
isolated git init -q -b main "$tmp/rails"
isolated git -C "$tmp/rails" fetch -q --no-tags --depth 1 https://github.com/rails/rails.git "$rails_rev"
isolated git -C "$tmp/rails" checkout -q -B main "$rails_rev"
environment+=(BUNDLE_LOCAL__RAILS="$tmp/rails")
isolated bundle install --jobs 4 --retry 3

isolated bundle exec bin/rails db:test:prepare
# Confirm the association-cache assumptions inside the request, independently
# of the response, table generator and Lean execution model.
if ! isolated bundle exec bin/rails test "$root/tests/fizzy/association_cache_test.rb" --seed 42 >"$tmp/cache.log" 2>&1; then
  cat "$tmp/cache.log"
  exit 1
fi
cat "$tmp/cache.log"
grep -Fxq 'JPL_CACHE associations=2' "$tmp/cache.log"
grep -Eq '^1 runs, [0-9]+ assertions, 0 failures, 0 errors, 0 skips' "$tmp/cache.log"

isolated JPL_ASSOCIATIONS="$root/.lake/build/bin/fizzy_associations" \
  JPL_LEAN_BIN="$lean_bin" JPL_BIN="$root/bin/jpl" JPL_TRACES="$tmp/traces.json" JPL_SCRATCH="$tmp" JPL_REVISION="$revision" \
  ruby "$root/tests/fizzy/mutations.rb"
