#!/bin/sh
# What to run on this machine before a release's tag (docs/release.md, "CI and releases"): the development build,
# @runtest, then every e2e suite the nightly runs (test/e2e/suites), three at a time, each three only once the load
# average is 10 or less. It ends with a table of every step and its result, and exits 1 when any failed.
#
#   scripts/release-check.sh [SUITE ...]   only these suites, after the same build and @runtest
#
# It needs what scripts/build.sh needs ($DARTEA, an opam switch's environment), Chrome, and test/e2e's packages (npm ci
# there). The release build in _build_release is built too when a suite needs it. Each suite's output and screenshots
# go to the scratch folder it prints first; a suite still running after 30 minutes is stopped and counts as failed.
set -u
root=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "release-check: $*" >&2; exit 2; }
[ -n "${DARTEA:-}" ] || fail "DARTEA is not set; it names the pinned Dartea compiler (docs/dev.md)"
command -v dune >/dev/null || fail "dune is missing; eval \$(opam env --switch=SWITCH --set-switch) first"
command -v node >/dev/null || fail "node is missing; install Node.js"
[ -d "$root/test/e2e/node_modules" ] || fail "test/e2e has no packages; run npm ci there first"
listed=$("$root/scripts/e2e-suites.sh" run) || exit 2
suites=$listed
if [ $# -gt 0 ]; then
  suites=""
  for name in "$@"; do
    line=$(printf '%s\n' "$listed" | awk -v name="$name" '$1 == name')
    [ -n "$line" ] || fail "$name is not a suite test/e2e/suites runs"
    suites=$(printf '%s\n%s' "$suites" "$line")
  done
fi
suites=$(printf '%s\n' "$suites" | grep -v '^$')
scratch=${TMPDIR:-/tmp}
out=$(mktemp -d "${scratch%/}/teaide-release-check-XXXXXX")
limit=1800
echo "release-check: output in $out"
ulimit -n 65536 2>/dev/null || ulimit -n 10240 2>/dev/null || true
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=maintenance.auto GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=gc.auto GIT_CONFIG_VALUE_1=0

said() { echo "$2" > "$out/$1.result"; }
step() {
  name=$1
  shift
  echo "release-check: $name"
  if "$@" > "$out/$name.log" 2>&1; then said "$name" pass; else said "$name" fail; tail -n 30 "$out/$name.log" >&2; fi
}
load() { uptime | sed -E 's/.*load averages?: *([0-9]+([.,][0-9]+)?).*/\1/' | tr , .; }
calm() {
  while awk -v load="$(load)" 'BEGIN { exit !(load > 10) }'; do
    echo "release-check: the load average is $(load), over 10; waiting"
    sleep 30
  done
}
suite() {
  name=$1
  build=$2
  (cd "$root/test/e2e" && exec node "$name.mjs" "$build" "$out/$name") > "$out/$name.log" 2>&1 &
  running=$!
  (sleep "$limit" && kill -TERM "$running" && echo "release-check: stopped after $limit s" >> "$out/$name.log") 2>/dev/null &
  watchdog=$!
  if wait "$running"; then said "$name" pass; else said "$name" fail; fi
  pkill -P "$watchdog" 2>/dev/null
  kill "$watchdog" 2>/dev/null
  echo "release-check: $name $(cat "$out/$name.result")"
}

step build "$root/scripts/build.sh"
if [ "$(cat "$out/build.result")" = pass ]; then
  step runtest dune build --root "$root" @runtest
  if printf '%s\n' "$suites" | grep -q ' release'; then
    step release-build dune build --root "$root" --profile release --build-dir _build_release @default
  fi
  printf '%s\n' "$suites" | {
    batch=0
    while read -r name needs; do
      case " $needs " in
        *" release "*) build=$root/_build_release ;;
        *) build=$root/_build/default ;;
      esac
      if [ "$batch" -eq 0 ]; then calm; fi
      suite "$name" "$build" &
      batch=$((batch + 1))
      if [ "$batch" -eq 3 ]; then
        wait
        batch=0
      fi
    done
    wait
  }
fi

failed=0
printf '\n%-28s %s\n' STEP RESULT
for name in build runtest release-build $(printf '%s\n' "$suites" | awk '{ print $1 }'); do
  case "$name" in
    release-build) [ -f "$out/$name.result" ] || continue ;;
  esac
  result=$(cat "$out/$name.result" 2>/dev/null || echo "not run")
  [ "$result" = pass ] || failed=$((failed + 1))
  printf '%-28s %s\n' "$name" "$result"
done
echo
if [ "$failed" -eq 0 ]; then
  echo "release-check: everything passed"
else
  echo "release-check: $failed failed or did not run; the logs are in $out"
  exit 1
fi
