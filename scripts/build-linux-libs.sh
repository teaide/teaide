#!/bin/sh
# Builds what a Linux release links statically, so that its programs need nothing of the system but glibc 2.35:
# libcurl over the system's OpenSSL and zlib, folded into one libcurl.a; the system's libev.a and libsqlite3.a; the objects of
# packaging/linux/glibc_floor.c and ca_bundle.c; and link_flags.sexp, the flags that link them. docs/release.md, "Linux".
#
#   scripts/build-linux-libs.sh
#
# It prints the folder it filled, ${XDG_CACHE_HOME:-~/.cache}/teaide/linux-libs/<arch>-<hash of what it holds>. With
# TEAIDE_LINUX_LIBS set to it, dune links teaide and teaide-mcp with its link_flags.sexp (the root dune file);
# scripts/package-linux.sh does so. curl's source comes from its GitHub release once, checked against the sha256
# pinned here, and is built only for HTTP and HTTPS. It needs a C compiler, libssl-dev, zlib1g-dev, libev-dev and libsqlite3-dev
# (packaging/build-machine.sh).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
curl_version=8.24.0
curl_sha256=fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
cache=${XDG_CACHE_HOME:-$HOME/.cache}/teaide/linux-libs

fail() { echo "build-linux-libs: $*" >&2; exit 1; }

[ "$(uname -s)" = Linux ] || fail "this builds the libraries of a Linux release; this machine runs $(uname -s)"
arch=$(uname -m)
archive() {
  path=$(cc -print-file-name="$1")
  [ -f "$path" ] || fail "this machine has no $1; install $2"
  echo "$path"
}
ssl=$(archive libssl.a libssl-dev)
crypto=$(archive libcrypto.a libssl-dev)
zlib=$(archive libz.a zlib1g-dev)
ev=$(archive libev.a libev-dev)
sqlite=$(archive libsqlite3.a libsqlite3-dev)
mkdir -p "$cache"

curl_archive="$cache/libcurl-$curl_version-$arch.a"
if [ ! -f "$curl_archive" ]; then
  source="$cache/curl-$curl_version.tar.xz"
  if [ ! -f "$source" ]; then
    echo "build-linux-libs: downloading curl $curl_version" >&2
    curl -fsSL -o "$source.part" \
      "https://github.com/curl/curl/releases/download/curl-$(echo "$curl_version" | tr . _)/curl-$curl_version.tar.xz"
    mv "$source.part" "$source"
  fi
  echo "$curl_sha256  $source" | sha256sum -c --status - || { rm -f "$source"; fail "curl-$curl_version.tar.xz does not match its pinned sha256"; }
  work=$(mktemp -d "$cache/curl.XXXXXX")
  tar -C "$work" -xJf "$source"
  echo "build-linux-libs: building libcurl $curl_version for HTTP and HTTPS" >&2
  (
    cd "$work/curl-$curl_version"
    ./configure --quiet --disable-shared --enable-static --with-openssl --with-zlib \
      --without-ca-bundle --without-ca-path --with-ca-fallback \
      --without-libpsl --without-brotli --without-zstd --without-nghttp2 --without-nghttp3 --without-ngtcp2 \
      --without-libidn2 --without-libssh --without-libssh2 --without-gssapi --without-libgsasl \
      --disable-ldap --disable-ldaps --disable-rtsp --disable-dict --disable-telnet --disable-tftp --disable-pop3 \
      --disable-imap --disable-smtp --disable-gopher --disable-mqtt --disable-ipfs --disable-ftp \
      --disable-file --disable-websockets --disable-docs --disable-manual >/dev/null
    make -s -C lib -j"$(nproc)" >/dev/null
  )
  cp "$work/curl-$curl_version/lib/.libs/libcurl.a" "$curl_archive.part"
  mv "$curl_archive.part" "$curl_archive"
  rm -rf "$work"
fi

stage=$(mktemp -d "$cache/stage.XXXXXX")
ar -M <<EOF
create $stage/libcurl.a
addlib $curl_archive
addlib $ssl
addlib $crypto
addlib $zlib
save
end
EOF
cp "$ev" "$stage/libev.a"
cp "$sqlite" "$stage/libsqlite3.a"
cc -O2 -Wall -Werror -c "$root/packaging/linux/glibc_floor.c" -o "$stage/glibc_floor.o"
cc -O2 -Wall -Werror -c "$root/packaging/linux/ca_bundle.c" -o "$stage/ca_bundle.o"
hash=$(cd "$stage" && cat libcurl.a libev.a libsqlite3.a glibc_floor.o ca_bundle.o | sha256sum | cut -c 1-16)
libs="$cache/$arch-$hash"
{
  printf '(-ccopt -L%s -ccopt %s/glibc_floor.o -ccopt %s/ca_bundle.o' "$libs" "$libs" "$libs"
  nm -g --defined-only "$stage/glibc_floor.o" | awk '$3 ~ /^__wrap_/ { sub(/^__wrap_/, "", $3); printf " -ccopt -Wl,--wrap=%s", $3 }'
  echo ')'
} > "$stage/link_flags.sexp"
if [ -d "$libs" ]; then rm -rf "$stage"; else mv "$stage" "$libs"; fi
echo "$libs"
