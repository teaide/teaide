#!/bin/sh
# Writes the Homebrew tap's files for a published release into TAP_DIR, a checkout of the tap teaide/homebrew-tap:
# release/homebrew/{Casks/teaide.rb,Formula/teaide.rb,README.md}, each url at Release.domain's /download/<VERSION>/ and
# each sha256 from that folder's SHA256SUMS (docs/release.md, "Other Unixes"). It commits nothing.
#
#   scripts/publish-homebrew.sh TAP_DIR [VERSION]
#
#   VERSION  the release to point at; the one https://<domain>/download/latest holds by default
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "publish-homebrew: $*" >&2; exit 1; }
[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: scripts/publish-homebrew.sh TAP_DIR [VERSION]"
tap=$1
[ -d "$tap" ] || fail "no folder $tap; clone the tap first (git clone https://github.com/teaide/homebrew-tap)"

dune build --root "$root" release/main.exe 2>/dev/null || fail "release/main.exe does not build; eval \$(opam env) first"
domain=$("$root/_build/default/release/main.exe" domain)
work=$(mktemp -d "${TMPDIR:-/tmp}/teaide-homebrew.XXXXXX")
trap 'rm -rf "$work"' EXIT
curl -fsSL "https://$domain/download/${2:-latest}/SHA256SUMS" -o "$work/SHA256SUMS" || fail "no SHA256SUMS at https://$domain/download/${2:-latest}/"
version=${2:-$(sed -n 's/^[0-9a-f]\{64\}  teaide-\([0-9][0-9.]*\)-linux-amd64\.tar\.gz$/\1/p' "$work/SHA256SUMS")}
case "$version" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "SHA256SUMS names no version such as 0.1.0 (found '$version')" ;; esac

mkdir -p "$tap/Casks" "$tap/Formula"
for part in Casks/teaide.rb Formula/teaide.rb; do
  awk -v version="$version" -v domain="$domain" -v sums="$work/SHA256SUMS" '
    function named(line) {
      gsub(/[0-9]+\.[0-9]+\.[0-9]+/, version, line)
      sub(/^[^"]*"/, "", line); sub(/".*$/, "", line); sub(/^.*\//, "", line)
      gsub(/#\{version\}/, version, line)
      return line
    }
    BEGIN { while ((getline line < sums) > 0) { split(line, field, "  "); sum[field[2]] = field[1] } }
    NR == FNR && /^ *url "https:\/\// && !/SHA256SUMS/ {
      if (waiting) { file[waiting] = named($0); waiting = 0 } else pending = named($0)
      next
    }
    NR == FNR && /^ *sha256 "/ { if (pending != "") { file[FNR] = pending; pending = "" } else waiting = FNR; next }
    NR == FNR { next }
    /^  version "/ { sub(/"[^"]*"/, "\"" version "\"") }
    /^ *(url|homepage) "https:\/\// { sub(/https:\/\/[^\/]*\//, "https://" domain "/") }
    /^ *url "https:\/\// && !/SHA256SUMS/ { gsub(/[0-9]+\.[0-9]+\.[0-9]+/, version) }
    /^ *sha256 "/ {
      if (!(file[FNR] in sum)) { print "SHA256SUMS lists no " file[FNR] > "/dev/stderr"; exit 1 }
      sub(/"[^"]*"/, "\"" sum[file[FNR]] "\"")
    }
    { print }
  ' "$root/release/homebrew/$part" "$root/release/homebrew/$part" > "$work/out" || fail "could not fill $part"
  mv "$work/out" "$tap/$part"
  echo "publish-homebrew: $tap/$part"
done
cp "$root/release/homebrew/README.md" "$tap/README.md"
grep -h 'url "' "$tap/Casks/teaide.rb" "$tap/Formula/teaide.rb" | grep -v SHA256SUMS | sed 's/.*url "//; s/".*//; s/#{version}/'"$version"'/g' |
  while read -r url; do curl -fsSI "$url" >/dev/null || fail "$url does not answer"; echo "publish-homebrew: $url answers"; done
echo "publish-homebrew: TeaIDE $version; now: cd $tap && brew style . && git commit -am 'teaide $version' && git push"
