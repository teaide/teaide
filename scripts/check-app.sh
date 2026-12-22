#!/bin/sh
# Checks that the phone app served at the release's app host is the release VERSION (docs/release.md, "The phone
# app"): it reads index.html, follows its phone.js, and takes the one release the script carries (Phone_release.version,
# the only dotted version literal in it). A CDN may serve the old files for a while after a deploy, so it asks again,
# with a fresh query each time, before it fails. It ends scripts/publish-app.sh, scripts/publish-download.sh and the
# release workflow's app job, so a release that skipped the phone app fails.
#
#   scripts/check-app.sh VERSION [ORIGIN]
#
#   VERSION  the release the app must be, e.g. 0.1.6
#   ORIGIN   where the app is served; the release's own (release/main.exe app-origin) when left out
#
# $CHECK_APP_TRIES (default 20) and $CHECK_APP_PAUSE (seconds, default 15) set how long it waits for the CDN.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "check-app: $*" >&2; exit 1; }
[ $# -eq 1 ] || [ $# -eq 2 ] || fail "usage: scripts/check-app.sh VERSION [ORIGIN]"
version=$1
case "$version" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "'$version' is not a version such as 0.1.0" ;; esac
origin=${2:-$(dune exec --root "$root" release/main.exe -- app-origin)}
origin=${origin%/}
tries=${CHECK_APP_TRIES:-20}
pause=${CHECK_APP_PAUSE:-15}
page=$(mktemp "${TMPDIR:-/tmp}/teaide-check-app.XXXXXX")
trap 'rm -f "$page"' EXIT

served() {
  fresh="fresh=$(date +%s)-$1"
  curl -fsS -H 'Cache-Control: no-cache' "$origin/?$fresh" -o "$page" || { echo "no index.html at $origin/"; return; }
  script=$(grep -oE '<script[^>]* src="[^"]*phone\.js[^"]*"' "$page" | sed 's/.* src="//; s/"$//' | head -n 1)
  [ -n "$script" ] || { echo "index.html at $origin/ loads no phone.js"; return; }
  case "$script" in http*) ;; /*) script=$origin$script ;; *) script=$origin/$script ;; esac
  case "$script" in *\?*) script="$script&$fresh" ;; *) script="$script?$fresh" ;; esac
  curl -fsS -H 'Cache-Control: no-cache' "$script" -o "$page" || { echo "no phone.js at $script"; return; }
  grep -oE '"[0-9]+\.[0-9]+\.[0-9]+"' "$page" | tr -d '"' | sort -u | tr '\n' ' ' | sed 's/ $//'
}

try=1
while :; do
  said=$(served "$try")
  [ "$said" = "$version" ] && { echo "check-app: $origin serves the phone app $version"; exit 0; }
  [ "$try" -lt "$tries" ] || break
  echo "check-app: $origin serves '$said', not $version yet (try $try of $tries); again in ${pause}s"
  sleep "$pause"
  try=$((try + 1))
done
fail "$origin still serves the phone app '$said', not $version: publish it (scripts/publish-app.sh, or the release workflow's app job), then run this again"
