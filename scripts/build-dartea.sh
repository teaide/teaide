#!/bin/sh
# Builds the Dartea compiler shell/dartea.pin names into DIR, a git checkout of github.com/jongleb/dartea at that commit
# (or tag v<version>), and prints the compiler's absolute path, the value of $DARTEA. A DIR that already holds that
# build is kept. For machines without the maintainer's checkout: CI and build machines (docs/dev.md, "The pinned Dartea").
#
#   DARTEA=$(scripts/build-dartea.sh DIR)
#
# It needs git and dune on the PATH (an opam switch with packaging/opam-packages). The build runs with dune's cache
# off, so the compiler is written fresh and is newer than its sources, as shell/pin/check.exe requires.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "build-dartea: $*" >&2; exit 1; }
[ $# -eq 1 ] || fail "usage: scripts/build-dartea.sh DIR"
dir=$1
pin=$(awk '$1 == "commit" || $1 == "version" { print $1 " " $2; exit }' "$root/shell/dartea.pin")
case "$pin" in
  "commit "*) ref=${pin#commit } ;;
  "version "*) ref=v${pin#version } ;;
  *) fail "shell/dartea.pin names no commit and no version" ;;
esac
[ -d "$dir/.git" ] || git clone -q https://github.com/jongleb/dartea.git "$dir"
dir=$(cd "$dir" && pwd -P)
want=$(git -C "$dir" rev-parse -q --verify "$ref^{commit}" 2>/dev/null || true)
[ -n "$want" ] || { git -C "$dir" fetch -q --tags origin; want=$(git -C "$dir" rev-parse --verify "$ref^{commit}"); }
compiler="$dir/_build/default/bin/main.exe"
if [ "$(git -C "$dir" rev-parse HEAD)" != "$want" ] || [ ! -x "$compiler" ] || [ -n "$(git -C "$dir" status --porcelain -- bin lib)" ]; then
  git -C "$dir" checkout -q --detach "$want"
  git -C "$dir" checkout -q -- bin lib
  echo "build-dartea: building Dartea $pin in $dir" >&2
  (cd "$dir" && DUNE_CACHE=disabled dune build --root . bin/main.exe >&2)
fi
echo "$compiler"
