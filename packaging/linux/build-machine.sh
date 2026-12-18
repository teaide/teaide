#!/bin/sh
# Sets up an Ubuntu 24.04 machine to build TeaIDE's programs for Linux (scripts/package-linux.sh): the C libraries,
# opam, and an OCaml 5.4 switch named $TEAIDE_OPAM_SWITCH (teaide by default) with what teaide.opam and vendor/teagent
# need, at the versions the Mac's switch has where a newer one changed its API. It runs as the person who builds, with
# sudo for apt, and may run again.
set -eu
switch=${TEAIDE_OPAM_SWITCH:-teaide}
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -q
sudo apt-get install -y -q build-essential git curl unzip rsync bubblewrap m4 pkg-config opam dpkg-dev file shellcheck \
  libcurl4-openssl-dev libsqlite3-dev libgmp-dev libev-dev libssl-dev zlib1g-dev
[ -d "$HOME/.opam" ] || opam init -y --bare --disable-sandboxing --no-setup
opam switch list -s | grep -qx "$switch" || opam switch create "$switch" ocaml-base-compiler.5.4.0 -y
eval "$(opam env --switch="$switch" --set-switch)"
opam install -y --assume-depexts jsonkit.1.1.0 ppxlib.0.39.0 dream.1.0.0 sqlgg.20260721 opentelemetry.0.91.1 \
  opentelemetry-client.0.91.1 opentelemetry-client-ocurl.0.91.1 opentelemetry-lwt.0.91.1 dune lwt yojson re digestif \
  base64 eqaf mirage-crypto mirage-crypto-ec mirage-crypto-rng qrc sqlite3 kdf trace mtime ocurl ambient-context-lwt \
  qcheck-core menhir cmdliner fpath bos rresult ezcurl tar tar-unix decompress zipc ppx_deriving ppx_deriving_yojson \
  ppx_jane non_empty_list base
echo "build-machine: ready (opam switch $switch)"
