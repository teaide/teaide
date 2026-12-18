#!/bin/sh
# Builds puppetx at the commit infra/cloud/puppetx.pin names into DIR, a git checkout of github.com/jongleb/puppetx,
# in an OCaml 4.14 switch $PUPPETX_OPAM_SWITCH (puppetx by default) with Rocq, and prints the folder to put in
# OCAMLPATH to build site.exe. A DIR that already holds that build is kept. For CI and machines without the maintainer's
# checkout; docs/dev.md, "The cloud, locally", renders the site by hand.
#
#   OCAMLPATH=$(infra/cloud/build-puppetx.sh DIR)
#
# It needs git and opam (initialised), and GMP's headers for Rocq.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
fail() { echo "build-puppetx: $*" >&2; exit 1; }
[ $# -eq 1 ] || fail "usage: infra/cloud/build-puppetx.sh DIR"
dir=$1
switch=${PUPPETX_OPAM_SWITCH:-puppetx}
commit=$(awk '$1 == "commit" { print $2; exit }' "$here/puppetx.pin")
[ -n "$commit" ] || fail "infra/cloud/puppetx.pin names no commit"
opam switch list -s | grep -qx "$switch" || opam switch create "$switch" ocaml-base-compiler.4.14.0 -y >&2
opam install -y --switch="$switch" --assume-depexts dune.3.23.1 ppxlib.0.35.0 fpath.0.7.3 rocq-core.9.2.0 \
  rocq-stdlib.9.2.0 >&2
[ -d "$dir/.git" ] || git clone -q https://github.com/jongleb/puppetx.git "$dir"
dir=$(cd "$dir" && pwd -P)
git -C "$dir" cat-file -e "$commit^{commit}" 2>/dev/null || git -C "$dir" fetch -q origin \
  || fail "cannot fetch github.com/jongleb/puppetx"
git -C "$dir" cat-file -e "$commit^{commit}" 2>/dev/null || fail "github.com/jongleb/puppetx has no commit $commit; push it"
if [ "$(git -C "$dir" rev-parse HEAD)" != "$commit" ] || [ ! -d "$dir/_build/install/default/lib/puppetx" ]; then
  git -C "$dir" checkout -q --detach "$commit"
  echo "build-puppetx: building puppetx $commit in $dir" >&2
  (cd "$dir" && opam exec --switch="$switch" -- dune build -p puppetx @install >&2)
fi
echo "$dir/_build/install/default/lib"
