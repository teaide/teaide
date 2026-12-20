#!/bin/sh
# Builds the example store (docs/store.md) from the six example apps, Snake, Lane Hop, the MCP apps and the vendors' integrations,
# packed, signed and published with the test key. Packing and ed25519 signing are deterministic, so the same sources give the same bytes.
# Usage, from the repository's root: examples/store/build.sh [path to teaide]
set -eu
teaide=${1:-_build/default/core/bin/main.exe}
store=examples/store
key=$store/keys/example.key
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
rm -rf "$store/packages" "$store/screenshots" "$store/index.json"
for folder in examples/apps/panel examples/apps/canvas examples/apps/server examples/apps/filesystem examples/apps/game examples/apps/eye-break $store/apps/snake $store/apps/playwright $store/apps/library-docs $store/apps/web-reader $store/apps/world-clock \
  $store/apps/github $store/apps/gitlab $store/apps/linear $store/apps/atlassian $store/apps/notion $store/apps/sentry $store/apps/datadog \
  $store/apps/grafana $store/apps/netlify $store/apps/cloudflare $store/apps/aws $store/apps/google-cloud $store/apps/azure $store/apps/postgres \
  $store/apps/supabase $store/apps/stripe $store/apps/kubernetes $store/apps/lane-hop; do
  [ -d "$folder" ] || continue
  package=$scratch/$(basename "$folder").teaapp
  TEAIDE_CONFIG=$scratch/config "$teaide" app pack "$folder" --out "$package" > /dev/null
  TEAIDE_CONFIG=$scratch/config "$teaide" app sign "$package" --key "$key" > /dev/null
  TEAIDE_CONFIG=$scratch/config "$teaide" app publish "$package" --store "$store" --title "TeaIDE example store" --key "$key"
done
