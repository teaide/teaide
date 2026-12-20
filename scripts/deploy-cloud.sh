#!/bin/sh
# Deploys the cloud server to the host `cloud` of an SSH config: the numbered steps of docs/dev.md, "The cloud,
# locally" (Puppet on the host, the binary, `puppet apply`, every library the binary links checked, the restart and
# /sign-in/providers asked). The one place these steps live: .github/workflows/cloud.yml runs it, and so does
# scripts/deploy-cloud-orb.sh from a Mac. The sign-in config.json (step 4) is never touched.
#
#   scripts/deploy-cloud.sh SSH_CONFIG SERVER SITE acme|internal [LANDING]
#
#   SSH_CONFIG  an SSH config with a Host `cloud` that logs in without a prompt
#   SERVER      the server binary for the host's processor (scripts/package-cloud.sh)
#   SITE        the rendered puppetx site (infra/cloud: site.exe OUT); rendered with --telemetry, the deploy stops
#               before it changes anything while the host lacks /etc/teaide-cloud/telemetry.env
#   LANDING     the landing page for the release's domain (scripts/package-landing.sh OUT), served from /var/www/teaide;
#               its download/ folder is scripts/publish-download.sh's and stays; "" leaves it as it is
#
# The host name, origin, port and processor come from release/main.exe as NAME, ORIGIN, PORT and ARCH (amd64|arm64).
# The single-quoted commands run on the host and expand there.
# shellcheck disable=SC2016
set -eu
fail() { echo "deploy-cloud: $*" >&2; exit 1; }
[ $# -ge 4 ] && [ $# -le 5 ] || fail "usage: scripts/deploy-cloud.sh SSH_CONFIG SERVER SITE acme|internal [LANDING]"
config=$1
server=$2
site=$3
certificates=$4
landing=${5:-}
: "${NAME:?NAME is the cloud host name (release/main.exe cloud-host)}"
: "${ORIGIN:?ORIGIN is the cloud origin (release/main.exe cloud-origin)}"
: "${PORT:?PORT is the cloud port (release/main.exe cloud-port)}"
: "${ARCH:?ARCH is the host processor, amd64 or arm64}"
[ -f "$server" ] || fail "no server binary at $server"
[ -f "$site/manifests/site.pp" ] || fail "no rendered site at $site"
[ -z "$landing" ] || [ -f "$landing/index.html" ] || fail "no landing page at $landing"
case "$certificates" in
  acme) through_caddy='' ;;
  internal) through_caddy='-k' ;;
  *) fail "certificates is acme or internal, not $certificates" ;;
esac
on() { ssh -F "$config" cloud "$@"; }

case "$(on uname -m)" in
  aarch64) host_arch=arm64 ;;
  x86_64) host_arch=amd64 ;;
  *) host_arch=other ;;
esac
[ "$host_arch" = "$ARCH" ] || fail "the host is $host_arch and this deploys the $ARCH server: set CLOUD_ARCH to the host's processor"

if grep -rqF /etc/teaide-cloud/telemetry.env "$site"; then
  echo "deploy-cloud: the telemetry settings are on the host"
  on 'sudo test -s /etc/teaide-cloud/telemetry.env' || fail "the site is rendered with --telemetry and the host has no /etc/teaide-cloud/telemetry.env: place it first (docs/observability.md, \"On the host\"), or deploy without CLOUD_TELEMETRY"
fi

echo "deploy-cloud: 2. Puppet on the host"
on 'command -v puppet >/dev/null || { sudo apt-get update -q && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q puppet; }'

echo "deploy-cloud: 3. the binary"
scp -q -F "$config" "$server" cloud:teaide-cloud
on 'sudo install -m 0755 teaide-cloud /usr/local/bin/teaide-cloud && rm teaide-cloud'

echo "deploy-cloud: 5. puppet apply"
on 'rm -rf site'
scp -q -r -F "$config" "$site" cloud:site
on 'sudo puppet apply --detailed-exitcodes --modulepath site/modules site/manifests/site.pp; code=$?; [ "$code" = 0 ] || [ "$code" = 2 ] || { echo "puppet apply failed ($code); while /etc/teaide-cloud/config.json is missing it stops at Exec[placed ...]: place it by hand (docs/dev.md, step 4)"; exit 1; }'

if [ -n "$landing" ]; then
  echo "deploy-cloud: the landing"
  on 'rm -rf landing'
  scp -q -r -F "$config" "$landing" cloud:landing
  on 'sudo rsync -a --delete --exclude /download/ --chown=root:root --chmod=D755,F644 landing/ /var/www/teaide/ && rm -rf landing'
fi

echo "deploy-cloud: every library the server links is on the host"
on 'missing=$(ldd /usr/local/bin/teaide-cloud | grep "not found" || true); [ -z "$missing" ] || { echo "the host lacks libraries the server links (add their packages to infra/cloud/site.ml):"; echo "$missing"; exit 1; }'

echo "deploy-cloud: 6. restart and check"
on 'sudo systemctl restart teaide-cloud'
on 'for _ in $(seq 1 20); do curl -fsS "http://127.0.0.1:'"$PORT"'/sign-in/providers" && exit 0; sleep 1; done; sudo systemctl status teaide-cloud --no-pager; sudo journalctl -u teaide-cloud -n 50 --no-pager; exit 1'
on "curl -fsS $through_caddy --resolve '$NAME:443:127.0.0.1' 'https://$NAME/sign-in/providers'"
[ "$certificates" = internal ] || curl -fsS --retry 5 --retry-delay 5 "$ORIGIN/sign-in/providers"
echo
echo "deploy-cloud: deployed; $ORIGIN/sign-in/providers answers"
