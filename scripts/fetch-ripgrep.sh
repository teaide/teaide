#!/bin/sh
# Fetches the ripgrep a release ships beside its programs, from ripgrep's own GitHub release, once, checked against the
# sha256 pinned here, and prints the folder it is in: rg and LICENSE-MIT. The Linux builds are static (musl).
#
#   scripts/fetch-ripgrep.sh
set -eu

version=16.0.0
fail() { echo "fetch-ripgrep: $*" >&2; exit 1; }
case "$(uname -sm)" in
  "Darwin arm64") target=aarch64-apple-darwin sha256=5a145656d5067144001bfce6648767fd3254599aa736f1ffdb7fb907760b8ca1 ;;
  "Linux x86_64") target=x86_64-unknown-linux-musl sha256=54268ab4643c00a290a29b0086066d64b3f56236dd805ec64629a86f9bd29fd0 ;;
  "Linux aarch64") target=aarch64-unknown-linux-musl sha256=374f1886be881e8e8683d7107278f7af1b6017fda75eb97de71f5783f42b0110 ;;
  *) fail "no ripgrep pinned for $(uname -sm)" ;;
esac
cache=${XDG_CACHE_HOME:-$HOME/.cache}/teaide/ripgrep
folder="$cache/ripgrep-$version-$target"
if [ ! -x "$folder/rg" ]; then
  mkdir -p "$cache"
  work=$(mktemp -d "$cache/fetch.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  echo "fetch-ripgrep: downloading ripgrep $version for $target" >&2
  curl -fsSL --retry 2 -o "$work/rg.tar.gz" "https://github.com/BurntSushi/ripgrep/releases/download/$version/ripgrep-$version-$target.tar.gz"
  if command -v sha256sum >/dev/null; then found=$(sha256sum "$work/rg.tar.gz"); else found=$(shasum -a 256 "$work/rg.tar.gz"); fi
  [ "${found%% *}" = "$sha256" ] || fail "ripgrep-$version-$target.tar.gz does not match its pinned sha256"
  tar -C "$work" -xzf "$work/rg.tar.gz"
  rm -rf "$folder"
  mv "$work/ripgrep-$version-$target" "$folder"
fi
echo "$folder"
