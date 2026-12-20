#!/bin/sh
# Publishes the phone app to the Cloudflare Pages project teaide-app, which serves the release's app host
# (docs/release.md, "The phone app"): the shell built from this checkout, packaged by scripts/package-app.sh with its
# _headers, deployed to the project's production branch. The project and its custom domain (the host of
# release/main.exe app-origin) are made through the Pages API when missing; the domain's DNS record is the zone's own
# (docs/release.md). Hosting is Cloudflare's, apart from the cloud host, so root on that host cannot change the page
# that seals the phone's traffic.
#
#   scripts/publish-app.sh [OUT]
#
#   OUT  where the packaged app is left; a fresh temporary folder when left out
#
# The API token is the keychain's generic password of account teaide, service cloudflare-pages (Cloudflare Pages Edit);
# it passes to wrangler through the environment and to curl on its standard input, never as an argument. The account id
# is $CLOUDFLARE_ACCOUNT_ID, else the keychain's generic password of account teaide, service cloudflare-account. $DARTEA names
# the pinned Dartea (docs/dev.md), as for any build of the shell.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "publish-app: $*" >&2; exit 1; }
[ $# -le 1 ] || fail "usage: scripts/publish-app.sh [OUT]"
project=teaide-app
out=${1:-$(mktemp -d "${TMPDIR:-/tmp}/teaide-app.XXXXXX")/app}
: "${DARTEA:?DARTEA is the pinned Dartea main.exe (docs/dev.md)}"
CLOUDFLARE_API_TOKEN=$(security find-generic-password -a teaide -s cloudflare-pages -w) ||
  fail "no Cloudflare token in the keychain: security add-generic-password -a teaide -s cloudflare-pages -w"
CLOUDFLARE_ACCOUNT_ID=${CLOUDFLARE_ACCOUNT_ID:-$(security find-generic-password -a teaide -s cloudflare-account -w 2>/dev/null || true)}
[ -n "$CLOUDFLARE_ACCOUNT_ID" ] ||
  fail "no Cloudflare account id: set CLOUDFLARE_ACCOUNT_ID or keep it in the keychain: security add-generic-password -a teaide -s cloudflare-account -w"
export CLOUDFLARE_API_TOKEN CLOUDFLARE_ACCOUNT_ID

dune build --root "$root" @default
(cd "$root/shell" && npm ci && npm run kit)
dune build --root "$root" @default
"$root/scripts/package-app.sh" "$root/_build/default/shell/www" "$out"

pages=https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/pages/projects
answer=$(mktemp "${TMPDIR:-/tmp}/teaide-pages.XXXXXX")
trap 'rm -f "$answer"' EXIT
api() {
  printf 'header = "Authorization: Bearer %s"\n' "$CLOUDFLARE_API_TOKEN" |
    curl -sS --fail-with-body -K - -o "$answer" "$@" || { cat "$answer" >&2; return 1; }
}
api "$pages/$project" 2>/dev/null ||
  api "$pages" --json "$(jq -nc --arg name "$project" '{name: $name, production_branch: "main"}')" ||
  fail "the Pages project $project is neither there nor made"
npx --yes wrangler@4 pages deploy "$out" --project-name "$project" --branch main \
  --commit-hash "$(git -C "$root" rev-parse HEAD)" --commit-message "$(git -C "$root" log -1 --format=%s)"
host=$(dune exec --root "$root" release/main.exe -- app-origin)
host=${host#https://}
api "$pages/$project/domains/$host" 2>/dev/null ||
  api "$pages/$project/domains" --json "$(jq -nc --arg name "$host" '{name: $name}')" ||
  fail "the Pages project $project has no custom domain $host and did not take it"
echo "publish-app: deployed $out to the Pages project $project, served at https://$host"
