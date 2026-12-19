#!/bin/sh
# Sets up a machine to build TeaIDE: the system's C libraries and tools, opam, and an OCaml 5.4 switch named
# $TEAIDE_OPAM_SWITCH (teaide by default) with the packages in packaging/opam-packages, the maintainer's test54 versions,
# and packaging/opam-overlay, the opam repository of our patched releases.
# Ubuntu 24.04 (an OrbStack build machine, a CI runner; apt through sudo, opam from packaging/install-opam.sh) or
# macOS (a CI runner; Homebrew). It runs as the person who builds and may run again: what is there already is kept.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
switch=${TEAIDE_OPAM_SWITCH:-teaide}
case "$(uname -s)" in
  Linux)
    export DEBIAN_FRONTEND=noninteractive
    sudo apt-get update -q
    sudo apt-get install -y -q build-essential git curl unzip rsync bubblewrap m4 pkg-config dpkg-dev rpm file \
      shellcheck libcurl4-openssl-dev libsqlite3-dev libgmp-dev libev-dev libssl-dev zlib1g-dev
    sh "$here/install-opam.sh"
    ;;
  Darwin)
    command -v brew >/dev/null || { echo "build-machine: Homebrew is missing" >&2; exit 1; }
    HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install --quiet opam pkgconf gmp libev openssl@3
    ;;
  *) echo "build-machine: no setup for $(uname -s); Ubuntu 24.04 and macOS only" >&2; exit 1 ;;
esac
[ -d "${OPAMROOT:-$HOME/.opam}" ] || opam init -y --bare --disable-sandboxing --no-setup
opam switch list -s | grep -qx "$switch" || opam switch create "$switch" ocaml-base-compiler.5.4.0 -y
opam repository remove teaide-overlay --all -y >/dev/null 2>&1 || true
opam repository add teaide-overlay "$here/opam-overlay" --switch="$switch" --this-switch -y
# shellcheck disable=SC2046
opam install -y --switch="$switch" --assume-depexts $(grep -v '^#' "$here/opam-packages")
echo "build-machine: ready (opam switch $switch)"
