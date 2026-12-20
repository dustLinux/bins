#!/usr/bin/env bash
set -euo pipefail
: "${TOOL:?}" "${ZIG_TARGET:?}" "${DIST:?}" "${WORK:?}"

NCURSES_VERSION="${NCURSES_VERSION:-6.5}"
NCURSES_SRC="$WORK/ncurses-src"
NCURSES_PREFIX="$WORK/ncurses"
curl -fsSL -o "$WORK/ncurses.tar.gz" "https://ftp.gnu.org/gnu/ncurses/ncurses-${NCURSES_VERSION}.tar.gz"
rm -rf "$NCURSES_SRC" "$NCURSES_PREFIX" && mkdir -p "$NCURSES_SRC"
tar -C "$NCURSES_SRC" --strip-components=1 -xf "$WORK/ncurses.tar.gz"
cd "$NCURSES_SRC"
./configure \
  --prefix="$NCURSES_PREFIX" \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static --enable-widec --with-termlib \
  --with-strip-program=true \
  --without-cxx --without-cxx-binding
make -j"$(nproc 2>/dev/null || echo 4)"
make install

cd "$WORK/src"
export CPPFLAGS="-I$NCURSES_PREFIX/include/ncursesw -I$NCURSES_PREFIX/include"
export LDFLAGS="-static -L$NCURSES_PREFIX/lib"
export LIBS="-lncursesw -ltinfow"
./configure \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static
make -j"$(nproc 2>/dev/null || echo 4)"
cp htop "$DIST/$TOOL"
