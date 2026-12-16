#!/usr/bin/env bash
# Quint 0.35 uses the old node-tar streaming API. Install the distribution
# shared by TLC and Apalache without downgrading the patched tar dependency.
set -eu
version=0.62.4
digest=8ac8488422c30d552735bae11b92a2d014d8e02e8608702acc08f9a2d8a9abb2
dest="${QUINT_HOME:-$HOME/.quint}/apalache-dist-$version"
if test -x "$dest/apalache/bin/apalache-mc" && test -s "$dest/apalache/lib/apalache.jar"; then
  exit 0
fi
mkdir -p "$dest"
tmp=$(mktemp -d "$dest/setup.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
(
  cd "$tmp"
  curl -fsSL --retry 4 "https://github.com/apalache-mc/apalache/releases/download/v$version/apalache.tgz" -o apalache.tgz
  echo "$digest  apalache.tgz" | shasum -a 256 -c -
  tar -xzf apalache.tgz
  test -x apalache/bin/apalache-mc
  test -s apalache/lib/apalache.jar
)
if test -e "$dest/apalache"; then
  echo "Incomplete installation at $dest/apalache. Check QUINT_HOME." >&2
  exit 1
fi
mv "$tmp/apalache" "$dest/"
