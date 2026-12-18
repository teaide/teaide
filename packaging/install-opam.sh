#!/bin/sh
# Installs opam 2.6.1's release binary as /usr/local/bin/opam on Linux (x86_64 or aarch64), checked by its digest,
# unless an opam is already on the PATH. Ubuntu's own opam 2.1 solves TeaIDE's switch very slowly. Used by
# packaging/build-machine.sh and CI (docs/release.md, "CI and releases").
set -eu
command -v opam >/dev/null && exit 0
case "$(uname -sm)" in
  "Linux x86_64") binary=opam-2.6.1-x86_64-linux digest=b533d393a6967150d6ef41cb3d71e147e93ecbabeb59e921aa412c0ae79ebe3d ;;
  "Linux aarch64") binary=opam-2.6.1-arm64-linux digest=8b24ef2f3f44a31763f54878454fb52afa1f2db7e00abed58b8d4e7ee7e290a6 ;;
  *) echo "install-opam: no opam binary for $(uname -sm); install opam yourself" >&2; exit 1 ;;
esac
download=$(mktemp -d "${TMPDIR:-/tmp}/opam.XXXXXX")
trap 'rm -rf "$download"' EXIT
curl -fsSL -o "$download/opam" "https://github.com/ocaml/opam/releases/download/2.6.1/$binary"
echo "$digest  $download/opam" | sha256sum -c - >/dev/null || { echo "install-opam: $binary does not match its digest" >&2; exit 1; }
sudo install -m 0755 "$download/opam" /usr/local/bin/opam
