#!/bin/sh
# Prints what CHANGELOG.md says about VERSION, the text under its "## VERSION" or "## VERSION · DATE" heading, for the
# GitHub Release's notes; stops when CHANGELOG.md has no entry for it (docs/release.md, "CI and releases").
#
#   scripts/release-notes.sh VERSION
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
[ $# -eq 1 ] || { echo "usage: scripts/release-notes.sh VERSION" >&2; exit 2; }
notes=$(awk -v version="$1" '
  /^## / { if (inside) exit; inside = ($2 == version && (NF == 2 || $3 == "·")); next }
  inside { print }
' "$root/CHANGELOG.md")
[ -n "$(printf '%s' "$notes" | tr -d ' \n')" ] || { echo "release-notes: CHANGELOG.md has no entry for $1" >&2; exit 1; }
printf '%s\n' "$notes" | sed -e '/./,$!d'
