#!/bin/sh
# Builds the cloud server (cloud/server/main.exe) for Linux on this machine's processor as
# dist/teaide-cloud-linux-<arch>, stripped, and names the Debian packages that hold the libraries it links; it stops
# when infra/cloud/site.ml does not install one of them on the host. docs/dev.md, "The cloud, locally".
#
#   scripts/package-cloud.sh [--no-build]
#
# It needs opam with the switch $TEAIDE_OPAM_SWITCH (test54 by default), and dpkg to name the packages.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "package-cloud: $*" >&2; exit 1; }
build=yes
for argument in "$@"; do
  case "$argument" in
    --no-build) build=no ;;
    *) fail "unknown option $argument (expected --no-build)" ;;
  esac
done
[ "$(uname -s)" = Linux ] || fail "this builds the cloud server for Linux; this machine runs $(uname -s)"
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) fail "no Linux build for $(uname -m) yet; x86_64 and aarch64 only" ;;
esac
if [ "$build" = yes ]; then
  [ -f "$root/vendor/teagent/dune-project" ] || fail "vendor/teagent is empty; run git submodule update --init --recursive vendor/teagent"
  if [ -z "${OPAM_SWITCH_PREFIX:-}" ]; then
    command -v opam >/dev/null || fail "opam is missing"
    eval "$(opam env --switch="${TEAIDE_OPAM_SWITCH:-test54}" --set-switch)"
  fi
  dune build --root "$root" cloud/server/main.exe
fi
server="$root/_build/default/cloud/server/main.exe"
[ -x "$server" ] || fail "_build/default/cloud/server/main.exe is missing; build without --no-build"
mkdir -p "$root/dist"
binary="$root/dist/teaide-cloud-linux-$arch"
install -m 0755 "$server" "$binary"
strip "$binary"
linked=$(ldd "$binary")
missing=$(echo "$linked" | grep 'not found' || true)
[ -z "$missing" ] || fail "the server links libraries this machine does not have: $missing"
packages=""
for library in $(objdump -p "$binary" | awk '$1 == "NEEDED" && $2 !~ /^ld-linux/ {print $2}'); do
  path=$(echo "$linked" | awk -v name="$library" '$1 == name && $3 ~ /^\// {print $3; exit}')
  owner=$(dpkg -S "$(readlink -f "$path")" 2>/dev/null | head -n 1 | cut -d: -f1) || owner=""
  [ -n "$owner" ] || fail "no package of this distribution holds $library ($path)"
  case " $packages " in *" $owner "*) ;; *) packages="$packages $owner" ;; esac
  case "$owner" in
    libc6) ;;
    *) grep -q "\"$owner\"" "$root/infra/cloud/site.ml" || fail "the server needs $owner ($library), which infra/cloud/site.ml does not install" ;;
  esac
done
echo "package-cloud: $binary ($(du -h "$binary" | awk '{print $1}')); its libraries come from:$packages"
