#!/bin/sh
# Assembles the landing page served at the release's domain from its approved board.
#
#   scripts/package-landing.sh OUT
#
# OUT gets index.html (docs/design/mockups/LandingHero.dc.html, under the product's own <title> and the app's icons,
# icon-192.png and apple-touch-icon.png from shell/www/icons), fonts.css and icons.css beside it, and the IBM Plex
# files under fonts/ (landing/fonts, SIL Open Font License 1.1).
set -eu
[ $# -eq 1 ] || { echo "usage: scripts/package-landing.sh OUT" >&2; exit 2; }
out=$1
root=$(cd "$(dirname "$0")/.." && pwd)
boards=$root/docs/design/mockups
rm -rf "$out"
mkdir -p "$out/fonts"
head='<title>TeaIDE — An IDE? An OS? You decide.</title><link rel="icon" type="image/png" href="/icon-192.png"><link rel="apple-touch-icon" href="/apple-touch-icon.png">'
sed "s#<title>[^<]*</title>#$head#" "$boards/LandingHero.dc.html" >"$out/index.html"
grep -q 'rel="apple-touch-icon"' "$out/index.html" || { echo "package-landing: the board has no <title> to replace" >&2; exit 1; }
cp "$root/shell/www/icons/icon-192.png" "$root/shell/www/icons/apple-touch-icon.png" "$out/"
sed 's#\.\./\.\./\.\./shell/www/fonts/#fonts/#g' "$boards/fonts.css" >"$out/fonts.css"
cp "$boards/icons.css" "$out/icons.css"
cp "$root/landing/privacy.html" "$out/privacy.html"
cp "$root"/landing/fonts/* "$out/fonts/"
missing=$(grep -o 'fonts/[^")]*' "$out/fonts.css" | sort -u | while read -r font; do [ -f "$out/$font" ] || echo "$font"; done)
[ -z "$missing" ] || { echo "package-landing: fonts.css names files landing/fonts lacks: $missing" >&2; exit 1; }
