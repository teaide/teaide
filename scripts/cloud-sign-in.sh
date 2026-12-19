#!/usr/bin/env bash
# Puts one sign-in provider's client on the cloud host without the secret passing through a file, a chat or the shell history.
# Usage: scripts/cloud-sign-in.sh github|google|microsoft [user@host]
set -euo pipefail

provider=${1:?github, google or microsoft}
host=${2:-ubuntu@84.12.19.186}
key=${CLOUD_KEY:-$HOME/.ssh/teaide_cloud}
case "$provider" in github | google | microsoft) ;; *) echo "github, google or microsoft" >&2; exit 2 ;; esac
ssh_=(ssh -i "$key" -o BatchMode=yes -o UserKnownHostsFile="$(dirname "$0")/../infra/cloud/known_hosts" "$host")

read -r -p "$provider Client ID: " id
read -r -s -p "$provider Client secret (hidden): " secret
echo
[ -n "$id" ] && [ -n "$secret" ] || { echo "both are needed" >&2; exit 2; }

current=$("${ssh_[@]}" 'sudo cat /etc/teaide-cloud/config.json 2>/dev/null || echo "{}"')
merged=$(jq -c --arg p "$provider" --arg id "$id" --arg secret "$secret" \
  '.[$p] = {client_id: $id, client_secret: $secret}' <<<"$current")
unset secret current

"${ssh_[@]}" 'umask 077 && sudo install -o teaide-cloud -g teaide-cloud -m 0600 /dev/stdin /etc/teaide-cloud/config.json && sudo systemctl restart teaide-cloud' <<<"$merged"
unset merged

origin="https://${host#*@}"
case "$host" in *@84.12.19.186) origin=https://84-12-19-186.sslip.io ;; esac
for _ in 1 2 3 4 5 6 7 8 9 10; do
  answer=$(curl -fsS -m 5 "$origin/sign-in/providers" 2>/dev/null) && break
  sleep 1
done
echo "$origin/sign-in/providers: ${answer:-no answer}"
