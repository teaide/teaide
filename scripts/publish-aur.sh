#!/bin/sh
# Writes the AUR package teaide-bin for a published release into AUR_DIR, a clone of
# ssh://aur@aur.archlinux.org/teaide-bin.git: release/aur/teaide-bin/{PKGBUILD,.SRCINFO} with pkgver, the sources at
# Release.domain's /download/<VERSION>/ and their sha256sums from that folder's SHA256SUMS (docs/release.md,
# "Other Unixes"). It commits nothing.
#
#   scripts/publish-aur.sh AUR_DIR [VERSION [PKGREL]]
#
#   VERSION  the release to point at; the one https://<domain>/download/latest holds by default
#   PKGREL   1 by default; raise it for a new PKGBUILD of the same version
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "publish-aur: $*" >&2; exit 1; }
[ $# -ge 1 ] && [ $# -le 3 ] || fail "usage: scripts/publish-aur.sh AUR_DIR [VERSION [PKGREL]]"
aur=$1
pkgrel=${3:-1}
[ -d "$aur" ] || fail "no folder $aur; clone the package first (git clone ssh://aur@aur.archlinux.org/teaide-bin.git)"
case "$pkgrel" in *[!0-9]* | "" | 0) fail "PKGREL is '$pkgrel', not a number from 1" ;; esac

dune build --root "$root" release/main.exe 2>/dev/null || fail "release/main.exe does not build; eval \$(opam env) first"
domain=$("$root/_build/default/release/main.exe" domain)
work=$(mktemp -d "${TMPDIR:-/tmp}/teaide-aur.XXXXXX")
trap 'rm -rf "$work"' EXIT
curl -fsSL "https://$domain/download/${2:-latest}/SHA256SUMS" -o "$work/SHA256SUMS" || fail "no SHA256SUMS at https://$domain/download/${2:-latest}/"
version=${2:-$(sed -n 's/^[0-9a-f]\{64\}  teaide-\([0-9][0-9.]*\)-linux-amd64\.tar\.gz$/\1/p' "$work/SHA256SUMS")}
case "$version" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "SHA256SUMS names no version such as 0.1.0 (found '$version')" ;; esac
sum() {
  found=$(awk -v name="$1" '$2 == name {print $1}' "$work/SHA256SUMS")
  [ -n "$found" ] || fail "SHA256SUMS lists no $1"
  echo "$found"
}
amd64=$(sum "teaide-$version-linux-amd64.tar.gz")
arm64=$(sum "teaide-$version-linux-arm64.tar.gz")

package="$root/release/aur/teaide-bin"
sed -e "s|^pkgver=.*|pkgver=$version|" -e "s|^pkgrel=.*|pkgrel=$pkgrel|" -e "s|^url=.*|url='https://$domain'|" \
  -e "s|https://[^/]*/download/|https://$domain/download/|" \
  -e "s|^sha256sums_x86_64=.*|sha256sums_x86_64=('$amd64')|" -e "s|^sha256sums_aarch64=.*|sha256sums_aarch64=('$arm64')|" \
  "$package/PKGBUILD" > "$aur/PKGBUILD"
sed -e "s|^	pkgver = .*|	pkgver = $version|" -e "s|^	pkgrel = .*|	pkgrel = $pkgrel|" -e "s|^	url = .*|	url = https://$domain|" \
  -e "s|^	source_x86_64 = .*|	source_x86_64 = https://$domain/download/$version/teaide-$version-linux-amd64.tar.gz|" \
  -e "s|^	source_aarch64 = .*|	source_aarch64 = https://$domain/download/$version/teaide-$version-linux-arm64.tar.gz|" \
  -e "s|^	sha256sums_x86_64 = .*|	sha256sums_x86_64 = $amd64|" -e "s|^	sha256sums_aarch64 = .*|	sha256sums_aarch64 = $arm64|" \
  "$package/.SRCINFO" > "$aur/.SRCINFO"
for arch in amd64 arm64; do
  url="https://$domain/download/$version/teaide-$version-linux-$arch.tar.gz"
  curl -fsSI "$url" >/dev/null || fail "$url does not answer"
done
echo "publish-aur: $aur/PKGBUILD and $aur/.SRCINFO for teaide-bin $version-$pkgrel"
echo "publish-aur: now, on Arch: cd $aur && makepkg --printsrcinfo | diff - .SRCINFO && git add PKGBUILD .SRCINFO && git commit -m 'teaide-bin $version-$pkgrel' && git push"
