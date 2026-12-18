#!/bin/sh
# Builds the Linux release from a Mac with OrbStack: the shell here (it needs the pinned Dartea), the programs in one
# Ubuntu 24.04 machine per processor, then dist/teaide-<VERSION>-linux-<arch>.tar.gz, dist/teaide_<VERSION>_<arch>.deb
# and dist/SHA256SUMS. docs/release.md, "Linux".
#
#   scripts/package-linux-orb.sh [--no-build] [MACHINE:ARCH ...]
#
#   --no-build     take the shell as _build/default holds it now
#   MACHINE:ARCH   the OrbStack machines to build in; teaide-build-arm64:arm64 and teaide-build-amd64:amd64 by default.
#                  A machine that does not exist is created and set up with packaging/linux/build-machine.sh (about
#                  half an hour; amd64 runs under Rosetta).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
build=yes
machines=""
for argument in "$@"; do
  case "$argument" in
    --no-build) build=no ;;
    *:arm64 | *:amd64) machines="$machines $argument" ;;
    *) echo "package-linux-orb: unknown argument $argument (expected --no-build or MACHINE:arm64|amd64)" >&2; exit 2 ;;
  esac
done
[ -n "$machines" ] || machines="teaide-build-arm64:arm64 teaide-build-amd64:amd64"

fail() { echo "package-linux-orb: $*" >&2; exit 1; }

command -v orb >/dev/null || fail "orb is missing; install OrbStack"
if [ "$build" = yes ]; then
  : "${DARTEA:=$HOME/Home/dartea/_build/default/bin/main.exe}"
  export DARTEA
  command -v opam >/dev/null || fail "opam is missing"
  eval "$(opam env --switch="${TEAIDE_OPAM_SWITCH:-test54}" --set-switch)"
  dune build --root "$root" @elements/elements
  [ -d "$root/shell/node_modules" ] || (cd "$root/shell" && IBM_TELEMETRY_DISABLED=true npm ci)
  said=$(cd "$root/shell" && npm run --silent kit 2>&1) || { echo "$said" >&2; fail "the shell's kit did not build"; }
  dune build --root "$root" @default
fi
mkdir -p "$root/dist"

for spec in $machines; do
  machine=${spec%:*}
  arch=${spec##*:}
  if ! orb list -q 2>/dev/null | grep -qx "$machine"; then
    echo "package-linux-orb: creating $machine ($arch) and setting it up"
    case "$arch" in
      amd64) orb create --arch amd64 ubuntu:noble "$machine" ;;
      arm64) orb create --arch arm64 ubuntu:noble "$machine" ;;
    esac
    orb -m "$machine" sh "$root/packaging/linux/build-machine.sh"
  fi
  echo "package-linux-orb: building in $machine"
  # shellcheck disable=SC2016
  orb -m "$machine" sh -c '
    set -eu
    rsync -a --delete --exclude=/_build --exclude=/dist --exclude=node_modules --exclude=.git --exclude=/demo/projects "$1/" "$HOME/teaide-src/"
    cd "$HOME/teaide-src"
    TEAIDE_OPAM_SWITCH=teaide scripts/package-linux.sh --assets "$1/_build/default"
    version=$(tr -d " \n" < VERSION)
    cp "dist/teaide-$version-linux-$2.tar.gz" "dist/teaide_${version}_$2.deb" "$1/dist/"
  ' sh "$root" "$arch"
done

(cd "$root/dist" && find . -maxdepth 1 -type f \( -name 'teaide-*.tar.gz' -o -name 'teaide_*.deb' -o -name 'TeaIDE-*.dmg' -o -name 'TeaIDE-*.zip' \) -exec shasum -a 256 {} + | sed 's|  \./|  |' | sort -k 2 > SHA256SUMS)
echo "package-linux-orb: $root/dist/SHA256SUMS"
cat "$root/dist/SHA256SUMS"
