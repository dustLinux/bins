#!/usr/bin/env bash
set -euo pipefail
: "${TOOL:?}" "${ZIG_TARGET:?}" "${DIST:?}"

# Minimal static curl: no TLS/zlib dependencies, so the binary is self-contained.
./configure \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static \
  --without-ssl --without-zlib --without-zstd --without-brotli \
  --without-libidn2 --without-libpsl \
  --disable-ldap --disable-ldaps --disable-manual --disable-libcurl-option
make -j"$(nproc 2>/dev/null || echo 4)"
cp src/curl "$DIST/$TOOL"
