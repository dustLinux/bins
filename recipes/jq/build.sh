#!/usr/bin/env bash
set -euo pipefail
: "${TOOL:?}" "${ZIG_TARGET:?}" "${DIST:?}"

./configure \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static \
  --with-oniguruma=builtin
make -j"$(nproc 2>/dev/null || echo 4)"
cp jq "$DIST/$TOOL"
