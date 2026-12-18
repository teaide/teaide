#!/bin/sh
# Installs TeaIDE from a release: curl -fsSL <base>/install.sh | sh
#
#   macOS (Apple silicon)  TeaIDE.app into /Applications (or ~/Applications when that is not writable)
#   Linux, as a person     the tarball into ~/.local/share/teaide, the command ~/.local/bin/teaide, a menu entry
#   Linux, as root         the .deb through apt when the distribution has it (curl … | sudo sh), else the tarball
#                          into /opt/teaide with /usr/local/bin/teaide
#
# Every download is checked against the release's SHA256SUMS. Variables:
#   TEAIDE_DOWNLOAD_BASE  where the release's files are (SHA256SUMS, the archives)
#   TEAIDE_INSTALL        deb or tarball, to choose on Linux instead of the default above
#   TEAIDE_PREFIX         the folder the tarball goes into; on macOS, the folder that gets TeaIDE.app
set -eu

base=${TEAIDE_DOWNLOAD_BASE:-https://teaide.invalid/download/latest}

say() { printf 'teaide: %s\n' "$*"; }
fail() { printf 'teaide: %s\n' "$*" >&2; exit 1; }

fetch() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 -o "$2" "$1" || fail "could not download $1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$2" "$1" || fail "could not download $1"
  else
    fail "neither curl nor wget is installed"
  fi
}

verified() {
  line=$(awk -v name="$1" '$2 == name || $2 == "*" name {print $1 "  " name; exit}' "$work/SHA256SUMS")
  [ -n "$line" ] || fail "SHA256SUMS does not list $1"
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$work" && printf '%s\n' "$line" | sha256sum -c - >/dev/null 2>&1) || fail "$1 does not match its checksum; nothing was installed"
  else
    (cd "$work" && printf '%s\n' "$line" | shasum -a 256 -c - >/dev/null 2>&1) || fail "$1 does not match its checksum; nothing was installed"
  fi
}

release_file() {
  name=$(awk -v pattern="$1" '{sub(/^\*/, "", $2)} $2 ~ pattern {print $2; exit}' "$work/SHA256SUMS")
  [ -n "$name" ] || fail "this release has no $2 (no file matching $1 in $base/SHA256SUMS)"
  printf '%s\n' "$name"
}

install_mac() {
  [ "$arch" = arm64 ] || fail "TeaIDE for macOS needs Apple silicon; there is no Intel build yet"
  name=$(release_file '^TeaIDE-[0-9.]+-macos-arm64[.]zip$' "macOS build")
  say "downloading $name"
  fetch "$base/$name" "$work/$name"
  verified "$name"
  mkdir "$work/app"
  ditto -x -k "$work/$name" "$work/app" || fail "could not unpack $name"
  [ -d "$work/app/TeaIDE.app" ] || fail "$name holds no TeaIDE.app"
  target=${TEAIDE_PREFIX:-/Applications}
  [ -w "$target" ] || { target="$HOME/Applications"; mkdir -p "$target"; }
  if [ -d "$target/TeaIDE.app" ]; then
    pgrep -f "$target/TeaIDE.app/Contents/MacOS/TeaIDE" >/dev/null 2>&1 && fail "TeaIDE is running; quit it and run this again"
    rm -rf "$target/TeaIDE.app"
  fi
  mv "$work/app/TeaIDE.app" "$target/TeaIDE.app"
  say "installed $target/TeaIDE.app ($("$target/TeaIDE.app/Contents/Helpers/teaide" version 2>/dev/null || echo "version unknown"))"
  say "open it from $target; the command line is $target/TeaIDE.app/Contents/Helpers/teaide"
}

install_deb() {
  name=$(release_file "^teaide_[0-9.]+_${arch}[.]deb\$" "Debian package for $arch")
  say "downloading $name"
  fetch "$base/$name" "$work/$name"
  verified "$name"
  chmod 644 "$work/$name"
  chmod 755 "$work"
  DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall "$work/$name" || fail "apt could not install $name"
  say "installed /opt/teaide ($(/usr/bin/teaide version 2>/dev/null || echo "version unknown")); run teaide, or open TeaIDE from the applications menu"
}

install_tarball() {
  name=$(release_file "^teaide-[0-9.]+-linux-${arch}[.]tar[.]gz\$" "Linux build for $arch")
  say "downloading $name"
  fetch "$base/$name" "$work/$name"
  verified "$name"
  mkdir "$work/tree"
  tar -xzf "$work/$name" -C "$work/tree" || fail "could not unpack $name"
  unpacked=$(find "$work/tree" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  [ -x "$unpacked/bin/teaide" ] || fail "$name holds no bin/teaide"
  if [ "$(id -u)" = 0 ]; then
    prefix=${TEAIDE_PREFIX:-/opt/teaide}
    bindir=/usr/local/bin
    share=/usr/local/share
  else
    prefix=${TEAIDE_PREFIX:-${XDG_DATA_HOME:-$HOME/.local/share}/teaide}
    bindir=$HOME/.local/bin
    share=${XDG_DATA_HOME:-$HOME/.local/share}
  fi
  mkdir -p "$(dirname "$prefix")" "$bindir" "$share/applications" "$share/icons/hicolor/scalable/apps"
  rm -rf "$prefix.new"
  mv "$unpacked" "$prefix.new"
  rm -rf "$prefix"
  mv "$prefix.new" "$prefix"
  ln -sfn "$prefix/bin/teaide" "$bindir/teaide"
  sed "s|^Exec=.*|Exec=$prefix/bin/teaide|" "$prefix/share/applications/teaide.desktop" > "$share/applications/teaide.desktop"
  cp "$prefix/share/icons/hicolor/scalable/apps/teaide.svg" "$share/icons/hicolor/scalable/apps/teaide.svg"
  if ! "$prefix/bin/teaide" version >/dev/null 2>&1; then
    missing=$(ldd "$prefix/bin/teaide" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')
    # shellcheck disable=SC1091
    family=$(. /etc/os-release 2>/dev/null && echo "${ID:-} ${ID_LIKE:-}")
    case " $family " in
      *" fedora "* | *" rhel "*) hint="sudo dnf install libev libcurl" ;;
      *" arch "*) hint="sudo pacman -S libev curl" ;;
      *" suse "* | *" opensuse "*) hint="sudo zypper install libev4 libcurl4" ;;
      *" debian "* | *" ubuntu "*) hint="sudo apt-get install libev4t64 libcurl4t64 (libev4 libcurl4 before Ubuntu 24.04)" ;;
      *) hint="install your distribution's libev and libcurl" ;;
    esac
    fail "installed in $prefix, but it does not start: it needs ${missing:-the libraries ldd $prefix/bin/teaide lists}; $hint, then run teaide"
  fi
  say "installed $prefix ($("$prefix/bin/teaide" version))"
  case ":$PATH:" in
    *":$bindir:"*) say "run teaide, or open TeaIDE from the applications menu" ;;
    *) say "run $bindir/teaide (add $bindir to PATH to type teaide), or open TeaIDE from the applications menu" ;;
  esac
}

main() {
  case "$(uname -m)" in
    x86_64 | amd64) arch=amd64 ;;
    aarch64 | arm64) arch=arm64 ;;
    *) fail "no TeaIDE build for $(uname -m)" ;;
  esac
  work=$(mktemp -d "${TMPDIR:-/tmp}/teaide-install.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  fetch "$base/SHA256SUMS" "$work/SHA256SUMS"
  case "$(uname -s)" in
    Darwin)
      [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] && arch=arm64
      install_mac
      ;;
    Linux)
      way=${TEAIDE_INSTALL:-}
      if [ -z "$way" ]; then
        if [ "$(id -u)" = 0 ] && command -v apt-get >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1; then way=deb; else way=tarball; fi
      fi
      case "$way" in
        deb)
          [ "$(id -u)" = 0 ] || fail "installing the .deb needs root: curl -fsSL $base/install.sh | sudo sh"
          install_deb
          ;;
        tarball) install_tarball ;;
        *) fail "TEAIDE_INSTALL is '$way'; expected deb or tarball" ;;
      esac
      ;;
    *) fail "no TeaIDE build for $(uname -s); macOS and Linux only for now" ;;
  esac
}

main "$@"
