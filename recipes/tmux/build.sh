#!/usr/bin/env bash
set -euo pipefail
: "${TOOL:?}" "${ZIG_TARGET:?}" "${DIST:?}" "${WORK:?}"

NCURSES_VERSION="${NCURSES_VERSION:-6.5}"
LIBEVENT_VERSION="${LIBEVENT_VERSION:-2.1.12-stable}"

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

LIBEVENT_SRC="$WORK/libevent-src"
LIBEVENT_PREFIX="$WORK/libevent"
curl -fsSL -o "$WORK/libevent.tar.gz" \
  "https://github.com/libevent/libevent/releases/download/release-${LIBEVENT_VERSION}/libevent-${LIBEVENT_VERSION}.tar.gz"
rm -rf "$LIBEVENT_SRC" "$LIBEVENT_PREFIX" && mkdir -p "$LIBEVENT_SRC"
tar -C "$LIBEVENT_SRC" --strip-components=1 -xf "$WORK/libevent.tar.gz"
cd "$LIBEVENT_SRC"
./configure \
  --prefix="$LIBEVENT_PREFIX" \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static \
  --disable-openssl --disable-libevent-regress --disable-samples
make -j"$(nproc 2>/dev/null || echo 4)"
make install

cd "$WORK/src"
# musl provides forkpty with const qualifiers; tmux's fallback declaration conflicts.
export CFLAGS="${CFLAGS:-} -DHAVE_FORKPTY=1"
export CPPFLAGS="-I$LIBEVENT_PREFIX/include -I$NCURSES_PREFIX/include/ncursesw -I$NCURSES_PREFIX/include"
export LDFLAGS="-static -L$LIBEVENT_PREFIX/lib -L$NCURSES_PREFIX/lib"
export LIBS="-levent -levent_core -lncursesw -ltinfow"
./configure \
  --host="$ZIG_TARGET" --build=x86_64-pc-linux-gnu \
  --disable-shared --enable-static
make -j"$(nproc 2>/dev/null || echo 4)"
cp tmux "$DIST/$TOOL"
