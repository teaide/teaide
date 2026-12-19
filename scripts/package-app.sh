#!/bin/sh
# Assembles the phone app served at the release's app host (docs/cloud.md, "The phone's browser through the cloud"):
# the built shell's www with the cloud's origin stamped into index.html, so the page signs in to the cloud and reaches
# its Mac through it. The same files a Mac's core serves; there, without the stamp, they talk to that core.
#
#   scripts/package-app.sh WWW OUT [CLOUD_ORIGIN]
#
#   WWW           the built shell (dune build, then npm run kit in shell/): _build/default/shell/www
#   CLOUD_ORIGIN  the cloud the page talks to; the release's own (release/main.exe cloud-origin) when left out
set -eu
fail() { echo "package-app: $*" >&2; exit 1; }
[ $# -eq 2 ] || [ $# -eq 3 ] || fail "usage: scripts/package-app.sh WWW OUT [CLOUD_ORIGIN]"
www=$1
out=$2
root=$(cd "$(dirname "$0")/.." && pwd)
cloud=${3:-$(dune exec --root "$root" release/main.exe -- cloud-origin)}
for file in index.html main.js host.js phone.js kit.js connect.js sw.js; do
  [ -f "$www/$file" ] || fail "the shell at $www lacks $file: build it first"
done
case "$cloud" in
  https://* | http://127.0.0.1:*) ;;
  *) fail "the cloud origin $cloud is neither https nor loopback" ;;
esac
rm -rf "$out"
mkdir -p "$out"
cp -R "$www"/. "$out"/
chmod -R u+w "$out"
sed "s#<meta charset=\"utf-8\">#<meta charset=\"utf-8\">\\
<meta name=\"teaide-cloud\" content=\"$cloud\">#" "$www/index.html" >"$out/index.html"
grep -q "name=\"teaide-cloud\" content=\"$cloud\"" "$out/index.html" || fail "index.html has no <meta charset> to stamp beside"
