#!/bin/sh
# Builds TeaIDE for Linux on this machine's processor (x86_64 or aarch64): a relocatable folder
# dist/teaide-<VERSION>-linux-<arch>/, its tarball, and a .deb and an .rpm that install it under /opt/teaide.
# docs/release.md, "Linux", says what is inside and how it starts.
#
#   scripts/package-linux.sh [--assets DIR] [--no-build] [--no-deb] [--no-rpm]
#
#   --assets DIR  take the shell, the packs and the skills from DIR, a _build/default built on another machine (the
#                 Mac: they do not depend on the platform), and build only the two programs here; without it the
#                 shell is built here too (scripts/build.sh), as on a CI runner
#   --no-build    package what _build holds now, without building again
#   --no-deb      make no .deb
#   --no-rpm      make no .rpm
#
# The programs link libcurl (with OpenSSL and zlib), SQLite and libev statically, from scripts/build-linux-libs.sh, so they
# need nothing of the system but glibc 2.35; the script stops when they link anything else or need a newer glibc.
#
# It needs opam with the switch $TEAIDE_OPAM_SWITCH (test54 by default), what scripts/build-linux-libs.sh needs, for the
# .deb dpkg-deb, and for the .rpm rpmbuild (Ubuntu's package rpm: a build tool only, nothing of it is shipped). Building
# the shell here also needs Node.js and $DARTEA, the pinned Dartea compiler (docs/dev.md; scripts/build-dartea.sh
# builds it).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
version=$(tr -d ' \n' < "$root/VERSION")
assets="$root/_build/default"
shell=here
build=yes
deb=yes
rpm=yes
while [ $# -gt 0 ]; do
  case "$1" in
    --assets) [ $# -ge 2 ] || { echo "package-linux: --assets needs a folder" >&2; exit 2; }; assets=$2; shell=elsewhere; shift ;;
    --no-build) build=no ;;
    --no-deb) deb=no ;;
    --no-rpm) rpm=no ;;
    *) echo "package-linux: unknown option $1 (expected --assets DIR, --no-build, --no-deb or --no-rpm)" >&2; exit 2 ;;
  esac
  shift
done

fail() { echo "package-linux: $*" >&2; exit 1; }

[ "$(uname -s)" = Linux ] || fail "this builds TeaIDE for Linux; this machine runs $(uname -s)"
case "$(uname -m)" in
  x86_64) arch=amd64 rpm_arch=x86_64 ;;
  aarch64 | arm64) arch=arm64 rpm_arch=aarch64 ;;
  *) fail "no Linux build for $(uname -m) yet; x86_64 and aarch64 only" ;;
esac
case "$version" in [0-9]*.[0-9]*.[0-9]*) ;; *) fail "VERSION holds '$version', not a version such as 0.1.0" ;; esac

built="$root/_build/default"
if [ "$build" = yes ]; then
  [ -f "$root/vendor/teagent/dune-project" ] || fail "vendor/teagent is empty; run git submodule update --init --recursive vendor/teagent"
  if [ -z "${OPAM_SWITCH_PREFIX:-}" ]; then
    command -v opam >/dev/null || fail "opam is missing"
    eval "$(opam env --switch="${TEAIDE_OPAM_SWITCH:-test54}" --set-switch)"
  fi
  TEAIDE_LINUX_LIBS=$("$root/scripts/build-linux-libs.sh")
  export TEAIDE_LINUX_LIBS
  echo "package-linux: building TeaIDE $version for linux-$arch (opam switch ${OPAM_SWITCH_PREFIX:-?}, static libraries from $TEAIDE_LINUX_LIBS)"
  case "$shell" in
    here) "$root/scripts/build.sh" --release ;;
    elsewhere) ;;
  esac
  dune build --root "$root" --profile release core/bin/main.exe integrations/teaide_mcp.exe
fi
grep -qx "let current = Release" "$built/core/build/build.ml" || fail "_build holds a development build, whose helpers may run on a plan login; build with scripts/build.sh --release"
for part in core/bin/main.exe integrations/teaide_mcp.exe; do
  [ -x "$built/$part" ] || fail "_build/default/$part is missing; build without --no-build"
done
assets=$(cd "$assets" && pwd -P) || fail "no folder $assets"
for part in shell/www/index.html shell/www/main.js shell/www/host.js shell/www/kit.js packs/home skills; do
  [ -e "$assets/$part" ] || fail "$assets/$part is missing; build the shell where the pinned Dartea is (docs/dev.md) and pass its _build/default as --assets"
done

dist="$root/dist"
name="teaide-$version-linux-$arch"
tree="$dist/$name"
echo "package-linux: assembling $tree"
rm -rf "$tree"
mkdir -p "$tree/bin" "$tree/share/applications" "$tree/share/icons/hicolor/scalable/apps"
cp "$built/core/bin/main.exe" "$tree/bin/teaide"
cp "$built/integrations/teaide_mcp.exe" "$tree/bin/teaide-mcp"
chmod 755 "$tree/bin/teaide" "$tree/bin/teaide-mcp"
strip "$tree/bin/teaide" "$tree/bin/teaide-mcp"
ripgrep=$("$root/scripts/fetch-ripgrep.sh")
install -m 755 "$ripgrep/rg" "$tree/bin/rg"
cp -RL "$assets/shell/www" "$tree/www"
cp -RL "$assets/packs" "$tree/packs"
cp -RL "$assets/skills" "$tree/skills"
find "$tree" -name dune -type f -delete
cp "$root/packaging/macos/AppIcon.svg" "$tree/share/icons/hicolor/scalable/apps/teaide.svg"
sed 's|__EXEC__|teaide|' "$root/packaging/linux/teaide.desktop" > "$tree/share/applications/teaide.desktop"
cp "$root/VERSION" "$root/THIRD_PARTY_NOTICES.md" "$tree/"
cp -R "$root/packaging/linux/licenses" "$tree/licenses"
cp "$ripgrep/LICENSE-MIT" "$tree/licenses/ripgrep.txt"
chmod -R u+w,go-w,a+rX "$tree"

linked=$(ldd "$tree/bin/teaide" "$tree/bin/teaide-mcp")
missing=$(echo "$linked" | grep 'not found' || true)
[ -z "$missing" ] || fail "the programs link libraries this machine does not have: $missing"
needed=$(objdump -p "$tree/bin/teaide" "$tree/bin/teaide-mcp" | awk '$1 == "NEEDED" && $2 !~ /^ld-linux/ {print $2}' | sort -u)
beyond_glibc=$(echo "$needed" | grep -vx 'libc\.so\.6\|libm\.so\.6' || true)
[ -z "$beyond_glibc" ] || fail "the programs link $(echo "$beyond_glibc" | tr '\n' ' ')beside glibc; build them with scripts/build-linux-libs.sh's TEAIDE_LINUX_LIBS"
glibc=$(objdump -T "$tree/bin/teaide" "$tree/bin/teaide-mcp" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -uV | tail -n 1)
glibc_floor=2.35
[ "$(printf '%s\n%s\n' "$glibc" "$glibc_floor" | sort -V | tail -n 1)" = "$glibc_floor" ] ||
  fail "the programs need glibc $glibc, above $glibc_floor (Ubuntu 22.04): $(objdump -T "$tree/bin/teaide" "$tree/bin/teaide-mcp" | awk -v v="GLIBC_$glibc" '$0 ~ "\\(" v "\\)" {print $NF}' | sort -u | tr '\n' ' ')"
echo "package-linux: the programs link $(echo "$needed" | tr '\n' ' ')and need glibc $glibc"

"$tree/bin/teaide" version --json | grep -q "\"version\": \"$version\"" || fail "the packaged core does not say version $version"
"$tree/bin/rg" --version >/dev/null || fail "the packaged ripgrep does not run"

tarball="$dist/$name.tar.gz"
rm -f "$tarball"
tar -C "$dist" --owner=0 --group=0 --numeric-owner -czf "$tarball" "$name"
echo "package-linux: $tarball ($(du -h "$tarball" | awk '{print $1}'))"

stage=$(mktemp -d "${TMPDIR:-/tmp}/teaide-package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
system="$stage/root"
mkdir -p "$system/opt" "$system/usr/bin" "$system/usr/share/applications" "$system/usr/share/icons/hicolor/scalable/apps"
cp -R "$tree" "$system/opt/teaide"
rm -rf "$system/opt/teaide/share"
ln -s /opt/teaide/bin/teaide "$system/usr/bin/teaide"
sed 's|__EXEC__|/usr/bin/teaide|' "$root/packaging/linux/teaide.desktop" > "$system/usr/share/applications/teaide.desktop"
cp "$root/packaging/macos/AppIcon.svg" "$system/usr/share/icons/hicolor/scalable/apps/teaide.svg"
chmod -R u+w,go-w,a+rX "$system"

if [ "$deb" = yes ]; then
  command -v dpkg-deb >/dev/null || fail "dpkg-deb is missing; pass --no-deb on a distribution without it"
  depends="libc6 (>= $glibc)"
  for library in $needed; do
    path=$(echo "$linked" | awk -v name="$library" '$1 == name && $3 ~ /^\// {print $3; exit}')
    owner=$(dpkg -S "$path" 2>/dev/null | head -n 1 | cut -d: -f1) || owner=""
    [ -n "$owner" ] || owner=$(dpkg -S "$(readlink -f "$path")" 2>/dev/null | head -n 1 | cut -d: -f1) || owner=""
    [ -n "$owner" ] || fail "no package of this distribution holds $library ($path)"
    case "$owner" in libc6) ;; *) case ", $depends," in *", $owner,"*) ;; *) depends="$depends, $owner" ;; esac ;; esac
  done
  debroot="$stage/deb"
  cp -R "$system" "$debroot"
  mkdir "$debroot/DEBIAN"
  size=$(du -sk "$debroot" | awk '{print $1}')
  cat > "$debroot/DEBIAN/control" <<EOF
Package: teaide
Version: $version
Architecture: $arch
Maintainer: TeaIDE team <noreply@teaide.dev>
Installed-Size: $size
Depends: $depends
Recommends: git, xdg-utils
Section: devel
Priority: optional
Description: An IDE where people review and agents write
 TeaIDE runs a local core and shows its page in a browser window: run
 teaide, or open TeaIDE from the applications menu.
EOF
  chmod -R u+w,go-w,a+rX "$debroot"
  package="$dist/teaide_${version}_$arch.deb"
  rm -f "$package"
  dpkg-deb --root-owner-group --build -Zxz "$debroot" "$package" >/dev/null
  echo "package-linux: $package ($(du -h "$package" | awk '{print $1}')), Depends: $depends"
fi

if [ "$rpm" = yes ]; then
  command -v rpmbuild >/dev/null || fail "rpmbuild is missing (sudo apt-get install rpm); pass --no-rpm on a machine without it"
  requires="glibc >= $glibc"
  for library in $needed; do requires="$requires, $library()(64bit)"; done
  mkdir -p "$stage/rpm/SPECS" "$stage/rpm/tmp"
  cat > "$stage/rpm/SPECS/teaide.spec" <<EOF
Name: teaide
Version: $version
Release: 1
Summary: An IDE where people review and agents write
License: FSL-1.1-ALv2
URL: https://teaide.dev
Packager: TeaIDE team <noreply@teaide.dev>
AutoReqProv: no
Requires: $requires
Recommends: git, xdg-utils

%description
TeaIDE runs a local core and shows its page in a browser window: run
teaide, or open TeaIDE from the applications menu.

%install
cp -a "$system/." "%{buildroot}/"

%files
%defattr(-,root,root,-)
/opt/teaide
/usr/bin/teaide
/usr/share/applications/teaide.desktop
/usr/share/icons/hicolor/scalable/apps/teaide.svg
EOF
  rpmbuild -bb --quiet --target "$rpm_arch-linux" --define "_topdir $stage/rpm" --define "_tmppath $stage/rpm/tmp" \
    --define "debug_package %{nil}" --define "__os_install_post %{nil}" --define "_build_id_links none" \
    --define "_binary_payload w6.xzdio" "$stage/rpm/SPECS/teaide.spec" >/dev/null
  package="$dist/teaide-$version-1.$rpm_arch.rpm"
  rm -f "$package"
  mv "$stage/rpm/RPMS/$rpm_arch/teaide-$version-1.$rpm_arch.rpm" "$package"
  echo "package-linux: $package ($(du -h "$package" | awk '{print $1}')), Requires: $requires"
fi

(cd "$dist" && find . -maxdepth 1 -type f \( -name 'teaide-*.tar.gz' -o -name 'teaide_*.deb' -o -name 'teaide-*.rpm' -o -name 'TeaIDE-*.dmg' -o -name 'TeaIDE-*.zip' \) -exec sha256sum {} + | sed 's|  \./|  |' | sort -k 2 > SHA256SUMS)
echo "package-linux: $dist/SHA256SUMS"
