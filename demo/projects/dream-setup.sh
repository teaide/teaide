#!/bin/sh
# Prepares Step 2 of the demo (demo/projects/dream, aantron/dream): an opam switch of its own with Dream's
# dependencies, ocaml-lsp-server and ocamlformat, and a built copy of the project whose _build the demo reuses.
# Idempotent: a second run only installs what is missing and rebuilds what changed. The user's other switches are
# never touched.
# Usage: demo/projects/dream-setup.sh
#   TEAIDE_DREAM_SWITCH  the switch name (default teaide-dream)
#   TEAIDE_CACHE         where the built copy lives (default ~/Library/Caches/teaide, or $XDG_CACHE_HOME/teaide,
#                        or ~/.cache/teaide off macOS)
# Prints the time each phase took. A first run takes about 13 minutes (the compiler and 165 packages); later
# runs take seconds.
set -e
here=$(cd "$(dirname "$0")" && pwd)
source="$here/dream"
switch=${TEAIDE_DREAM_SWITCH:-teaide-dream}
compiler=ocaml-base-compiler.5.4.0
if [ -n "$TEAIDE_CACHE" ]; then cache=$TEAIDE_CACHE
elif [ "$(uname)" = Darwin ]; then cache=$HOME/Library/Caches/teaide
else cache=${XDG_CACHE_HOME:-$HOME/.cache}/teaide; fi
built="$cache/dream-build"
if [ ! -f "$source/dream.opam" ]; then
  echo "demo/projects/dream is empty: run git submodule update --init demo/projects/dream" >&2
  exit 1
fi
command -v opam >/dev/null || { echo "opam is not installed: https://opam.ocaml.org/doc/Install.html" >&2; exit 1; }
phase() { echo "== $1"; started=$(date +%s); }
took() { echo "   $(( $(date +%s) - started )) s"; }

phase "switch $switch ($compiler)"
if opam switch list --short 2>/dev/null | grep -qx "$switch"; then
  echo "   exists"
else
  opam switch create "$switch" "$compiler" --no-switch -y
fi
took

phase "packages"
# Dream's own dependencies (dream, dream-pure, dream-httpaf), what its unit and expect tests and the examples the
# demo builds need, and the tools: the language server and the formatter. bisect_ppx (coverage) needs ppxlib < 0.36,
# which does not build on OCaml 5.4, so coverage is left out.
packages="base-unix bigarray-compat camlp-streams caqti caqti-lwt conf-libev digestif fmt graphql_parser graphql-lwt
lambdasoup lwt lwt_ppx lwt_ssl logs magic-mime markup mirage-ptime mirage-crypto mirage-crypto-rng multipart_form
multipart_form-lwt ptime ssl stringext uri yojson base64 bigstringaf hmap gluten gluten-lwt-unix h2.0.13.0 h2-lwt-unix
httpun httpun-lwt-unix httpun-ws alcotest ppx_expect.v0.17.3 ppx_yojson_conv caqti-driver-sqlite3 crunch
ocaml-lsp-server ocamlformat"
installed=$(opam list --switch "$switch" --installed --short $(for p in $packages; do echo "${p%%.*}"; done) 2>/dev/null | wc -l | tr -d ' ')
wanted=$(echo $packages | wc -w | tr -d ' ')
if [ "$installed" -ge "$wanted" ]; then
  echo "   all $wanted installed"
else
  opam install --switch "$switch" -y $packages
fi
took

phase "build cache $built"
patch="$here/dream-demo/dream.patch"
stamp="$(git -C "$source" rev-parse HEAD) $(cksum < "$patch" | cut -d' ' -f1)"
if [ -f "$built/.teaide-stamp" ] && [ "$(cat "$built/.teaide-stamp")" = "$stamp" ]; then
  echo "   at $stamp"
else
  rm -rf "$built"
  mkdir -p "$cache"
  git clone -q "$source" "$built"
  git -C "$built" apply "$patch"
fi
(cd "$built" && opam exec --switch "$switch" -- dune build --root . @check @default @ocaml-index 2>&1 | tail -20)
echo "$stamp" > "$built/.teaide-stamp"
took
echo "ready: demo/run.sh --step 2"
