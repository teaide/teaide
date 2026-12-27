#!/bin/sh
# Assembles the phone app served at the release's app host (docs/cloud.md, "The phone's browser through the cloud"):
# the built shell's www with the cloud's origin stamped into index.html, so the page signs in to the cloud and reaches
# its Mac through it, and a _headers file with the same content security policy for Cloudflare Pages. The same files a
# Mac's core serves; there, without the stamp, they talk to that core.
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
for file in index.html main.js host.js phone.js look.js kit.js connect.js sw.js; do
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
# Only this origin's own scripts run, never inline ones, and the page talks only to itself and to its cloud.
link=$(printf '%s' "$cloud" | sed 's#^http#ws#')
policy="default-src 'self'; script-src 'self'; connect-src 'self' $cloud $link; img-src 'self' data: blob: https:; style-src 'self' 'unsafe-inline'; font-src 'self' data:; media-src 'self' blob:; worker-src 'self' blob:; manifest-src 'self'; object-src 'none'; base-uri 'none'; form-action 'self'"
# The same policy as a header for Cloudflare Pages (scripts/publish-app.sh), which also forbids framing the page; every
# file is revalidated, so a page never runs beside an older script, and no-transform keeps Cloudflare's injections out.
cat >"$out/_headers" <<HEADERS
/*
  Content-Security-Policy: $policy; frame-ancestors 'none'
  Cache-Control: public, max-age=0, must-revalidate, no-transform
  X-Content-Type-Options: nosniff
  Referrer-Policy: no-referrer
  Strict-Transport-Security: max-age=31536000
HEADERS
sed "s#<meta charset=\"utf-8\">#<meta charset=\"utf-8\">\\
<meta http-equiv=\"Content-Security-Policy\" content=\"$policy\">\\
<meta name=\"teaide-cloud\" content=\"$cloud\">#" "$www/index.html" >"$out/index.html"
grep -q "name=\"teaide-cloud\" content=\"$cloud\"" "$out/index.html" || fail "index.html has no <meta charset> to stamp beside"
grep -q "script-src 'self';" "$out/index.html" || fail "index.html did not take the content security policy"
grep -q "<script>" "$out/index.html" && fail "index.html has an inline script, which the policy refuses"
true
