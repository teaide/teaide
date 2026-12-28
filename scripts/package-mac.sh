#!/bin/sh
# Builds TeaIDE.app for macOS on Apple silicon, its disk image and its zip: the core and the shell with the pinned
# Dartea, the Swift launcher, then dist/TeaIDE.app, dist/TeaIDE-<VERSION>.dmg and dist/TeaIDE-<VERSION>-macos-arm64.zip
# (what scripts/install.sh downloads), with dist/SHA256SUMS. The disk image opens as the window its board draws
# (docs/design/mockups/DmgWindow.dc.html), laid out by Finder. docs/release.md says what is inside and how a first
# launch goes on another Mac.
#
#   scripts/package-mac.sh [--debug] [--no-build] [--no-dmg]
#
#   --debug     the launcher allows the Web Inspector (right-click, Inspect Element)
#   --no-build  package what _build holds now, without building it again
#   --no-dmg    stop at dist/TeaIDE.app, without the disk image and the zip
#
# It needs Xcode's command line tools (swiftc, codesign, hdiutil, SetFile), a logged-in session for Finder, opam with
# the switch $TEAIDE_OPAM_SWITCH (test54 by default), Node.js, and $DARTEA: the absolute path of the pinned Dartea
# compiler (docs/dev.md, "The pinned Dartea").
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

minimum=$(plutil -extract LSMinimumSystemVersion raw "$root/packaging/macos/Info.plist")
built="$root/_build/default"
if [ "$build" = yes ]; then
  : "${DARTEA:=$HOME/Home/dartea/_build/default/bin/main.exe}"
  MACOSX_DEPLOYMENT_TARGET=$minimum
  export DARTEA MACOSX_DEPLOYMENT_TARGET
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
swiftc -swift-version 5 $swift_flags -target "arm64-apple-macos$minimum" -module-name TeaIDE \
  -o "$contents/MacOS/TeaIDE" "$root"/packaging/macos/Launcher/*.swift -framework AppKit -framework WebKit

cp "$built/core/bin/main.exe" "$contents/Helpers/teaide"
cp "$built/integrations/teaide_mcp.exe" "$contents/Helpers/teaide-mcp"
ripgrep=$("$root/scripts/fetch-ripgrep.sh")
cp "$ripgrep/rg" "$contents/Helpers/rg"
cp "$ripgrep/LICENSE-MIT" "$contents/Resources/LICENSE-ripgrep"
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
chmod 755 "$contents/MacOS/TeaIDE" "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp" "$contents/Helpers/rg"
plutil -lint "$contents/Info.plist" >/dev/null

machos=$(find "$app" -type f -exec sh -c 'file -b "$1" | grep -q "^Mach-O" && echo "$1"' sh {} \;)
for program in "$contents/MacOS/TeaIDE" "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp" "$contents/Helpers/rg"; do
  printf '%s\n' "$machos" | grep -qxF "$program" || fail "$(basename "$program") is not a Mach-O program"
done
for program in $machos; do
  foreign=$(otool -L "$program" | tail -n +2 | awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true)
  [ -z "$foreign" ] || fail "$(basename "$program") links libraries a Mac may not have, which the app would have to carry in Contents/Frameworks: $foreign"
  for minos in $(vtool -show-build "$program" | awk '$1 == "minos" {print $2}'); do
    [ "$(printf '%s\n%s\n' "$minos" "$minimum" | sort -V | tail -n 1)" = "$minimum" ] \
      || fail "${program#"$app/"} needs macOS $minos, above the app's LSMinimumSystemVersion $minimum; build it with MACOSX_DEPLOYMENT_TARGET=$minimum"
  done
  vtool -show-build "$program" | grep -q minos || fail "${program#"$app/"} says no minimum macOS (LC_BUILD_VERSION)"
done

identity=${TEAIDE_SIGN_IDENTITY:--}
case "$identity" in
  -) signing="--timestamp=none" ;;
  *) signing="--options runtime --timestamp" ;;
esac
# shellcheck disable=SC2086
for program in "$contents/Helpers/teaide" "$contents/Helpers/teaide-mcp" "$contents/Helpers/rg"; do codesign --force --sign "$identity" $signing "$program" 2>/dev/null; done
# shellcheck disable=SC2086
codesign --force --sign "$identity" $signing "$app" 2>/dev/null
codesign --verify --strict --deep "$app" || fail "the signature ($identity) does not verify"

"$contents/Helpers/teaide" version --json | grep -q "\"version\": \"$version\"" || fail "the bundled core does not say version $version"
"$contents/Helpers/rg" --version >/dev/null || fail "the bundled ripgrep does not run"

if [ "$image" = yes ]; then
  for tool in osascript SetFile; do command -v "$tool" >/dev/null || fail "$tool is missing; install Xcode's command line tools (xcode-select --install)"; done
  dmg="$dist/TeaIDE-$version.dmg"
  stage=$(mktemp -d "${TMPDIR:-/tmp}/teaide-dmg.XXXXXX")
  files="$stage/files"
  mount="$stage/volume"
  trap 'hdiutil detach -quiet -force "$mount" 2>/dev/null || :; rm -rf "$stage"' EXIT
  mkdir -p "$files/.background" "$mount"
  cp -R "$app" "$files/TeaIDE.app"
  ln -s /Applications "$files/Applications"
  cp "$root/packaging/macos/dmg-background.tiff" "$files/.background/background.tiff"
  cat > "$files/First launch.txt" <<EOF
TeaIDE $version

Drag TeaIDE to Applications, then open it.

This build is not signed by an identified developer yet, so macOS asks once:
- macOS 15 and later: open TeaIDE once and choose Done, then
  System Settings › Privacy & Security › "TeaIDE was blocked to protect your Mac" › Open Anyway.
- macOS 14 and earlier: right-click TeaIDE in Applications, choose Open, then Open.
- Or in Terminal: xattr -dr com.apple.quarantine /Applications/TeaIDE.app

TeaIDE uses this Mac's git (and, when you have them, claude, Chrome, opam and node).
The start screen says which of them it did not find.
EOF
  # The window opened from the image, as its board draws it (docs/design/mockups/DmgWindow.dc.html): Finder lays it
  # out in a writable copy and keeps the layout in the volume's .DS_Store; the bounds add its 32 pt title bar. Finder
  # needs a logged-in session, and the first run asks once whether this terminal may control Finder. The volume's
  # icon goes in after Finder is done, since Finder drops a .VolumeIcon.icns it finds while laying out.
  # Now and then macOS says a disk image is busy for a moment, so each step on it is tried three times, and says why it failed.
  image() {
    for try in 1 2 3; do
      said=$(hdiutil "$@" 2>&1) && return
      echo "package-mac: hdiutil $1, try $try: $said" >&2
      sleep 5
    done
    return 1
  }
  writable="$stage/TeaIDE-rw.dmg"
  image create -volname "TeaIDE $version" -srcfolder "$files" -fs HFS+ -format UDRW \
    -size "$(( $(du -sm "$files" | awk '{print $1}') + 16 ))m" -ov "$writable"
  image attach -readwrite -noverify -noautoopen -mountpoint "$mount" "$writable"
  osascript - "$mount" <<'EOF' >/dev/null || fail "Finder did not lay out the disk image's window; allow this terminal to control Finder (System Settings › Privacy & Security › Automation) and run again"
on run {mount}
  tell application "Finder"
    set theDisk to (POSIX file mount) as alias
    open theDisk
    set theWindow to container window of folder theDisk
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set pathbar visible of theWindow to false
    set bounds of theWindow to {200, 120, 200 + 680, 120 + 32 + 440}
    set theOptions to icon view options of theWindow
    set arrangement of theOptions to not arranged
    set icon size of theOptions to 112
    set text size of theOptions to 12
    set label position of theOptions to bottom
    set shows item info of theOptions to false
    set shows icon preview of theOptions to false
    set background picture of theOptions to ((POSIX file (mount & "/.background/background.tiff")) as alias)
    set position of item "TeaIDE.app" of folder theDisk to {190, 168}
    set position of item "Applications" of folder theDisk to {490, 168}
    set position of item "First launch.txt" of folder theDisk to {590, 344}
    update theDisk without registering applications
    delay 1
    close theWindow
  end tell
end run
EOF
  waited=0
  until [ -s "$mount/.DS_Store" ]; do
    [ "$waited" -lt 20 ] || fail "Finder did not write the disk image's .DS_Store"
    sleep 0.5; waited=$((waited + 1))
  done
  cp "$root/packaging/macos/AppIcon.icns" "$mount/.VolumeIcon.icns"
  SetFile -c icnC "$mount/.VolumeIcon.icns"
  SetFile -a C "$mount"
  rm -rf "$mount/.fseventsd" "$mount/.Trashes"
  chmod -Rf go-w "$mount"
  sync
  image detach "$mount" || image detach -force "$mount"
  rm -f "$dmg"
  image convert "$writable" -format UDZO -imagekey zlib-level=9 -ov -o "$dmg"
  image verify "$dmg"
  echo "package-mac: $dmg ($(du -h "$dmg" | awk '{print $1}'))"
  zip="$dist/TeaIDE-$version-macos-arm64.zip"
  rm -f "$zip"
  ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
  echo "package-mac: $zip ($(du -h "$zip" | awk '{print $1}'))"
  (cd "$dist" && find . -maxdepth 1 -type f \( -name 'teaide-*.tar.gz' -o -name 'teaide_*.deb' -o -name 'TeaIDE-*.dmg' -o -name 'TeaIDE-*.zip' \) -exec shasum -a 256 {} + | sed 's|  \./|  |' | sort -k 2 > SHA256SUMS)
fi
echo "package-mac: $app ($(du -sh "$app" | awk '{print $1}'), $flavour)"
