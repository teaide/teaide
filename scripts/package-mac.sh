#!/bin/sh
# Builds TeaIDE.app for macOS on Apple silicon, its disk image and its zip: the core and the shell with the pinned
# Dartea, the Swift launcher, then dist/TeaIDE.app, dist/TeaIDE-<VERSION>.dmg and dist/TeaIDE-<VERSION>-macos-arm64.zip
# (what scripts/install.sh downloads), with dist/SHA256SUMS. docs/release.md says what is inside and how a first launch
# goes on another Mac.
#
#   scripts/package-mac.sh [--debug] [--no-build] [--no-dmg]
#
#   --debug     the launcher allows the Web Inspector (right-click, Inspect Element)
#   --no-build  package what _build holds now, without building it again
#   --no-dmg    stop at dist/TeaIDE.app, without the disk image and the zip
#
# It needs Xcode's command line tools (swiftc, codesign, hdiutil), opam with the switch $TEAIDE_OPAM_SWITCH (test54 by
# default), Node.js, and $DARTEA: the absolute path of the pinned Dartea compiler (docs/dev.md, "The pinned Dartea").
# It signs ad hoc; $TEAIDE_SIGN_IDENTITY names a Developer ID certificate in a keychain to sign with it instead, with
# the hardened runtime, ready for notarisation (docs/release.md, "CI and releases").
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
version=$(tr -d ' \n' < "$root/VERSION")
flavour=release
build=yes
image=yes
for argument in "$@"; do
  case "$argument" in
    --debug) flavour=debug ;;
    --no-build) build=no ;;
    --no-dmg) image=no ;;
    *) echo "package-mac: unknown option $argument (expected --debug, --no-build or --no-dmg)" >&2; exit 2 ;;
  esac
done

fail() { echo "package-mac: $*" >&2; exit 1; }

[ "$(uname -sm)" = "Darwin arm64" ] || fail "this builds the app for macOS on Apple silicon; this machine is $(uname -sm)"
for tool in swiftc codesign hdiutil otool; do command -v "$tool" >/dev/null || fail "$tool is missing; install Xcode's command line tools (xcode-select --install)"; done
case "$version" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "VERSION holds '$version', not a version such as 0.1.0" ;; esac

built="$root/_build/default"
if [ "$build" = yes ]; then
  : "${DARTEA:=$HOME/Home/dartea/_build/default/bin/main.exe}"
  export DARTEA
  command -v opam >/dev/null || fail "opam is missing"
  eval "$(opam env --switch="${TEAIDE_OPAM_SWITCH:-test54}" --set-switch)"
  echo "package-mac: building TeaIDE $version (opam switch ${TEAIDE_OPAM_SWITCH:-test54}, Dartea $DARTEA)"
  "$root/scripts/build.sh" --release
fi
grep -qx "let current = Release" "$built/core/build/build.ml" || fail "_build holds a development build, whose helpers may run on a plan login; build with scripts/build.sh --release"
for part in core/bin/main.exe integrations/teaide_mcp.exe shell/www/index.html shell/www/main.js shell/www/host.js shell/www/kit.js packs/home skills; do
  [ -e "$built/$part" ] || fail "_build/default/$part is missing; build without --no-build"
done

dist="$root/dist"
app="$dist/TeaIDE.app"
contents="$app/Contents"
echo "package-mac: assembling $app"
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$contents/Resources"

case "$flavour" in
  release) swift_flags="-O" ;;
  debug) swift_flags="-Onone -g -D DEBUG" ;;
esac
# shellcheck disable=SC2086
swiftc -swift-version 5 $swift_flags -target arm64-apple-macos13.0 -module-name TeaIDE \
  -o "$contents/MacOS/TeaIDE" "$root"/packaging/macos/Launcher/*.swift -framework AppKit -framework WebKit

cp "$built/core/bin/main.exe" "$contents/Helpers/teaide"
cp "$built/integrations/teaide_mcp.exe" "$contents/Helpers/teaide-mcp"
cp -RL "$built/shell/www" "$contents/Resources/www"
cp -RL "$built/packs" "$contents/Resources/packs"
cp -RL "$built/skills" "$contents/Resources/skills"
find "$contents/Resources" -name dune -type f -delete
cp "$root/packaging/macos/AppIcon.icns" "$contents/Resources/AppIcon.icns"
cp "$root/THIRD_PARTY_NOTICES.md" "$contents/Resources/THIRD_PARTY_NOTICES.md"
cp "$root/VERSION" "$contents/Resources/VERSION"
sed "s/__VERSION__/$version/g" "$root/packaging/macos/Info.plist" > "$contents/Info.plist"
printf 'APPL????' > "$contents/PkgInfo"
chmod -R u+w,go-w "$app"
chmod 755 "$contents/MacOS/TeaIDE" "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp"
plutil -lint "$contents/Info.plist" >/dev/null

for program in "$contents/MacOS/TeaIDE" "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp"; do
  foreign=$(otool -L "$program" | tail -n +2 | awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true)
  [ -z "$foreign" ] || fail "$(basename "$program") links libraries a Mac may not have, which the app would have to carry in Contents/Frameworks: $foreign"
done

identity=${TEAIDE_SIGN_IDENTITY:--}
case "$identity" in
  -) signing="--timestamp=none" ;;
  *) signing="--options runtime --timestamp" ;;
esac
# shellcheck disable=SC2086
for program in "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp"; do codesign --force --sign "$identity" $signing "$program" 2>/dev/null; done
# shellcheck disable=SC2086
codesign --force --sign "$identity" $signing "$app" 2>/dev/null
codesign --verify --strict --deep "$app" || fail "the signature ($identity) does not verify"

"$contents/Helpers/teaide" version --json | grep -q "\"version\": \"$version\"" || fail "the bundled core does not say version $version"

if [ "$image" = yes ]; then
  dmg="$dist/TeaIDE-$version.dmg"
  stage=$(mktemp -d "${TMPDIR:-/tmp}/teaide-dmg.XXXXXX")
  trap 'rm -rf "$stage"' EXIT
  cp -R "$app" "$stage/TeaIDE.app"
  ln -s /Applications "$stage/Applications"
  cat > "$stage/First launch.txt" <<EOF
TeaIDE $version

Drag TeaIDE to Applications, then open it.

This build is not signed by an identified developer yet, so macOS asks once:
- macOS 14 and earlier: right-click TeaIDE in Applications, choose Open, then Open.
- macOS 15 and later: open it once, choose Done, then System Settings, Privacy & Security,
  "TeaIDE was blocked to protect your Mac", Open Anyway.
- Or in Terminal: xattr -dr com.apple.quarantine /Applications/TeaIDE.app

TeaIDE uses this Mac's git (and, when you have them, claude, Chrome, opam and node).
The start screen says which of them it did not find.
EOF
  rm -f "$dmg"
  hdiutil create -quiet -volname "TeaIDE $version" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$dmg"
  hdiutil verify -quiet "$dmg"
  echo "package-mac: $dmg ($(du -h "$dmg" | awk '{print $1}'))"
  zip="$dist/TeaIDE-$version-macos-arm64.zip"
  rm -f "$zip"
  ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
  echo "package-mac: $zip ($(du -h "$zip" | awk '{print $1}'))"
  (cd "$dist" && find . -maxdepth 1 -type f \( -name 'teaide-*.tar.gz' -o -name 'teaide_*.deb' -o -name 'TeaIDE-*.dmg' -o -name 'TeaIDE-*.zip' \) -exec shasum -a 256 {} + | sed 's|  \./|  |' | sort -k 2 > SHA256SUMS)
fi
echo "package-mac: $app ($(du -sh "$app" | awk '{print $1}'), $flavour)"
