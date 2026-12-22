#!/bin/sh
# The e2e suites test/e2e/suites lists, once it holds a line for every .mjs file in test/e2e and a file for every line.
# The nightly (.github/workflows/nightly.yml) and scripts/release-check.sh read them here.
#
#   scripts/e2e-suites.sh run   one line per suite to run: SUITE [webkit] [release]
#   scripts/e2e-suites.sh mac   one line per suite only a Mac runs: SUITE REASON
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
e2e=$root/test/e2e
fail() { echo "e2e-suites: $*" >&2; exit 1; }
[ $# -eq 1 ] || fail "usage: scripts/e2e-suites.sh run|mac"
case "$1" in
  run | mac) ;;
  *) fail "usage: scripts/e2e-suites.sh run|mac, not $1" ;;
esac
lines=$(grep -v -e '^#' -e '^[[:space:]]*$' "$e2e/suites")
odd=$(printf '%s\n' "$lines" | awk '
  $1 == "run" { for (i = 3; i <= NF; i++) if ($i != "webkit" && $i != "release") { print; next } next }
  $1 == "mac" { if (NF < 3) print; next }
  $1 == "helper" { if (NF != 2) print; next }
  { print }')
[ -z "$odd" ] || fail "test/e2e/suites: lines that do not read as run SUITE [webkit] [release], mac SUITE REASON or helper FILE:
$odd"
twice=$(printf '%s\n' "$lines" | awk '{ print $2 }' | sort | uniq -d)
[ -z "$twice" ] || fail "test/e2e/suites names these more than once: $twice"
for file in "$e2e"/*.mjs; do
  name=$(basename "$file" .mjs)
  printf '%s\n' "$lines" | awk -v name="$name" '$2 == name { found = 1 } END { exit !found }' ||
    fail "test/e2e/$name.mjs has no line in test/e2e/suites: add it as run, mac or helper"
done
for name in $(printf '%s\n' "$lines" | awk '{ print $2 }'); do
  [ -f "$e2e/$name.mjs" ] || fail "test/e2e/suites names $name, which test/e2e lacks"
done
printf '%s\n' "$lines" | awk -v kind="$1" '$1 == kind { $1 = ""; sub(/^ /, ""); print }'
