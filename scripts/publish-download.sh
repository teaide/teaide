#!/bin/sh
# Publishes release files on the cloud host, served by the landing's Caddy at https://<domain>/download/
# (docs/release.md, "Downloads"). Each file goes to download/<VERSION>/ under its own name, and the Mac disk image, the
# .debs and the .rpms also to stable names: download/TeaIDE.dmg, download/teaide_amd64.deb and download/teaide_arm64.deb,
# which the landing links to, and download/teaide_x86_64.rpm and download/teaide_aarch64.rpm. download/latest points at
# the newest <VERSION> (the install script's download base), and each folder gets a SHA256SUMS of what it serves,
# computed on the host. Files are root's, 0644.
#
#   scripts/publish-download.sh FILE...
#
#   FILE  dist/TeaIDE-<VERSION>.dmg, dist/TeaIDE-<VERSION>-macos-arm64.zip, dist/teaide_<VERSION>_<arch>.deb,
#         dist/teaide-<VERSION>-1.<x86_64|aarch64>.rpm, dist/teaide-<VERSION>-linux-<arch>.tar.gz or
#         _build/default/scripts/install.sh; every versioned name carries
#         the same <VERSION>
#
# The host is ubuntu@84.12.19.186 ($CLOUD_HOST) with the key ~/.ssh/teaide_cloud ($CLOUD_KEY), checked against
# infra/cloud/known_hosts. The domain comes from release/main.exe, which it builds. It ends with scripts/check-app.sh:
# the phone app must already be VERSION (scripts/publish-app.sh), or it fails.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "publish-download: $*" >&2; exit 1; }
[ $# -gt 0 ] || fail "usage: scripts/publish-download.sh FILE..."
host=${CLOUD_HOST:-ubuntu@84.12.19.186}
key=${CLOUD_KEY:-$HOME/.ssh/teaide_cloud}
served=/var/www/teaide/download

dune build --root "$root" release/main.exe 2>/dev/null || fail "release/main.exe does not build; eval \$(opam env) first"
domain=$("$root/_build/default/release/main.exe" domain)
version=""
stage=$(mktemp -d "${TMPDIR:-/tmp}/teaide-download.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/stable" "$stage/versioned"
for file in "$@"; do
  [ -f "$file" ] || fail "no file at $file"
  name=$(basename "$file")
  stable=""
  case "$name" in
    TeaIDE-*-macos-arm64.zip) named=${name#TeaIDE-}; named=${named%-macos-arm64.zip} ;;
    TeaIDE-*.dmg) named=${name#TeaIDE-}; named=${named%.dmg}; stable=TeaIDE.dmg ;;
    teaide_*_amd64.deb | teaide_*_arm64.deb)
      arch=${name##*_}; arch=${arch%.deb}; named=${name#teaide_}; named=${named%_*}; stable=teaide_$arch.deb ;;
    teaide-*-1.x86_64.rpm | teaide-*-1.aarch64.rpm)
      arch=${name%.rpm}; arch=${arch##*.}; named=${name#teaide-}; named=${named%-1.*}; stable=teaide_$arch.rpm ;;
    teaide-*-linux-amd64.tar.gz | teaide-*-linux-arm64.tar.gz) named=${name#teaide-}; named=${named%-linux-*} ;;
    install.sh) named="" ;;
    *) fail "$name is not a release file (see the usage at the top of this script)" ;;
  esac
  if [ -n "$named" ]; then
    case "$named" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "$name carries '$named', not a version such as 0.1.0" ;; esac
    [ -z "$version" ] || [ "$version" = "$named" ] || fail "$name is version $named and another file is $version"
    version=$named
  fi
  cp "$file" "$stage/versioned/$name"
  [ -z "$stable" ] || cp "$file" "$stage/stable/$stable"
done
[ -n "$version" ] || fail "no file names a version; install.sh goes with the release files it installs"

ssh_() { ssh -i "$key" -o BatchMode=yes -o UserKnownHostsFile="$root/infra/cloud/known_hosts" "$host" "$@"; }
echo "publish-download: copying $# file(s) of $version to $host"
ssh_ 'rm -rf download-stage'
scp -q -r -i "$key" -o BatchMode=yes -o UserKnownHostsFile="$root/infra/cloud/known_hosts" "$stage" "$host:download-stage"
# shellcheck disable=SC2016
ssh_ sh -s "$served" "$version" <<'EOF'
set -eu
served=$1
version=$2
sums() { (cd "$1" && find . -maxdepth 1 -type f ! -name SHA256SUMS | sed 's|^\./||' | sort | xargs -r sha256sum) | sudo install -o root -g root -m 0644 /dev/stdin "$1/SHA256SUMS"; }
sudo install -d -o root -g root -m 0755 "$served" "$served/$version"
for file in download-stage/versioned/*; do sudo install -o root -g root -m 0644 "$file" "$served/$version/"; done
for file in download-stage/stable/*; do if [ -e "$file" ]; then sudo install -o root -g root -m 0644 "$file" "$served/"; fi; done
sudo ln -sfn "$version" "$served/latest"
sums "$served/$version"
sums "$served"
rm -rf download-stage
EOF

served_as() {
  url="https://$domain/download/$1"
  size=$(wc -c < "$2" | tr -d ' ')
  length=$(curl -fsSI "$url" | tr -d '\r' | awk 'tolower($1) == "content-length:" {print $2}')
  [ "$length" = "$size" ] || fail "$url answers with '$length' bytes, not $size"
  echo "publish-download: $url ($size bytes)"
}
for file in "$stage"/stable/*; do if [ -e "$file" ]; then served_as "$(basename "$file")" "$file"; fi; done
for file in "$stage"/versioned/*; do served_as "$version/$(basename "$file")" "$file"; done
curl -fsS "https://$domain/download/SHA256SUMS"
echo "publish-download: https://$domain/download/latest -> $version"
"$root/scripts/check-app.sh" "$version" ||
  fail "the downloads are $version but the phone app is not: an older phone app beside these Macs must never be left; run scripts/publish-app.sh"
