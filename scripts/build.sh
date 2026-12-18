#!/bin/sh
# Builds everything dune's @default holds, the shell included, in the order docs/dev.md ("Build order") gives: the
# elements, the shell's kit (npm), then @default with the pinned Dartea. The release scripts and CI build through it.
#
#   scripts/build.sh
#
# It needs dune on the PATH (an opam switch's environment), Node.js, and $DARTEA: the absolute path of the pinned Dartea
# compiler (docs/dev.md, "The pinned Dartea"; scripts/build-dartea.sh builds it).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "build: $*" >&2; exit 1; }
[ -f "$root/vendor/teagent/dune-project" ] || fail "vendor/teagent is empty; run git submodule update --init --recursive vendor/teagent"
[ -n "${DARTEA:-}" ] || fail "DARTEA is not set; it names the pinned Dartea compiler (docs/dev.md)"
command -v dune >/dev/null || fail "dune is missing; eval \$(opam env --switch=SWITCH --set-switch) first"
command -v npm >/dev/null || fail "npm is missing; install Node.js"
dune build --root "$root" @elements/elements
[ -d "$root/shell/node_modules" ] || (cd "$root/shell" && IBM_TELEMETRY_DISABLED=true npm ci --no-audit --no-fund)
said=$(cd "$root/shell" && npm run --silent kit 2>&1) || { echo "$said" >&2; fail "the shell's kit did not build"; }
dune build --root "$root" @default
