#!/usr/bin/env bash
set -euo pipefail

# Usage: ./scripts/build-one.sh <tool> <target>
# Targets: x86_64-linux-musl | aarch64-linux-musl | armv7-linux-musleabihf
# Builds one tool from manifest/tools.json into dist/<target>/<tool>

TOOL="${1:?tool name required}"
TARGET="${2:-x86_64-linux-musl}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist/$TARGET"
WORK="$ROOT/.work/$TOOL-$TARGET"
MANIFEST="$ROOT/manifest/tools.json"
mkdir -p "$DIST" "$WORK"

log() { echo "[build-one] $*" >&2; }
die() { echo "[build-one] ERROR: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }
have() { command -v "$1" >/dev/null 2>&1; }

need python3
need curl
need tar

TOOL_JSON="$(python3 - "$MANIFEST" "$TOOL" <<'PY'
import json,sys
m=json.load(open(sys.argv[1]))
name=sys.argv[2]
for t in m['tools']:
    if t['name']==name:
        print(json.dumps(t)); sys.exit(0)
print('NOT_FOUND'); sys.exit(2)
PY
)" || true
[ "$TOOL_JSON" != "NOT_FOUND" ] && [ -n "$TOOL_JSON" ] || die "tool '$TOOL' not found in manifest"

field() { python3 -c "import json,sys; t=json.loads(sys.argv[1]); print(t.get(sys.argv[2],''))" "$TOOL_JSON" "$1"; }
STRATEGY="$(field strategy)"
VERSION="$(field version)"
log "tool=$TOOL version=$VERSION target=$TARGET strategy=$STRATEGY"

case "$TARGET" in
  x86_64-linux-musl)        ZIG_TARGET="x86_64-linux-musl";      GOARCH=amd64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="x86_64-unknown-linux-musl" ;;
  x86_64-linux-muslx32)     ZIG_TARGET="x86_64-linux-muslx32";   GOARCH=amd64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="" ;; # rust/go have no muslx32
  i486-linux-musl)          ZIG_TARGET="x86-linux-musl";         GOARCH=386;   GOARM=; GO386=softfloat; GOMIPS=; RUST_TARGET="i586-unknown-linux-musl" ;;
  i686-linux-musl)          ZIG_TARGET="x86-linux-musl";         GOARCH=386;   GOARM=; GO386=softfloat; GOMIPS=; RUST_TARGET="i686-unknown-linux-musl" ;;
  aarch64-linux-musl)       ZIG_TARGET="aarch64-linux-musl";     GOARCH=arm64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="aarch64-unknown-linux-musl" ;;
  aarch64_be-linux-musl)    ZIG_TARGET="aarch64_be-linux-musl";  GOARCH=arm64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="" ;;
  armv7-linux-musleabihf)   ZIG_TARGET="arm-linux-musleabihf";   GOARCH=arm;   GOARM=7; GO386=; GOMIPS=; RUST_TARGET="armv7-unknown-linux-musleabihf" ;;
  armv7-linux-musleabi)     ZIG_TARGET="arm-linux-musleabi";     GOARCH=arm;   GOARM=7; GO386=; GOMIPS=; RUST_TARGET="armv7-unknown-linux-musleabi" ;;
  armv6-linux-musleabihf)   ZIG_TARGET="arm-linux-musleabihf";   GOARCH=arm;   GOARM=6; GO386=; GOMIPS=; RUST_TARGET="arm-unknown-linux-musleabihf" ;;
  armv6-linux-musleabi)     ZIG_TARGET="arm-linux-musleabi";     GOARCH=arm;   GOARM=6; GO386=; GOMIPS=; RUST_TARGET="arm-unknown-linux-musleabi" ;;
  armv5-linux-musleabihf)   ZIG_TARGET="arm-linux-musleabihf";   GOARCH=arm;   GOARM=5; GO386=; GOMIPS=; RUST_TARGET="arm-unknown-linux-musleabihf" ;;
  armv5-linux-musleabi)     ZIG_TARGET="arm-linux-musleabi";     GOARCH=arm;   GOARM=5; GO386=; GOMIPS=; RUST_TARGET="arm-unknown-linux-musleabi" ;;
  armeb-linux-musleabihf)   ZIG_TARGET="armeb-linux-musleabihf"; GOARCH=armbe; GOARM=5; GO386=; GOMIPS=; RUST_TARGET="" ;;
  armeb-linux-musleabi)     ZIG_TARGET="armeb-linux-musleabi";   GOARCH=armbe; GOARM=5; GO386=; GOMIPS=; RUST_TARGET="" ;;
  riscv64-linux-musl)       ZIG_TARGET="riscv64-linux-musl";     GOARCH=riscv64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="riscv64gc-unknown-linux-musl" ;;
  riscv32-linux-musl)       ZIG_TARGET="riscv32-linux-musl";     GOARCH=riscv32; GOARM=; GO386=; GOMIPS=; RUST_TARGET="riscv32gc-unknown-linux-musl" ;;
  loongarch64-linux-musl)   ZIG_TARGET="loongarch64-linux-musl"; GOARCH=loong64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="loongarch64-unknown-linux-musl" ;;
  powerpc-linux-musl)       ZIG_TARGET="powerpc-linux-musl";     GOARCH=ppc;   GOARM=; GO386=; GOMIPS=; RUST_TARGET="powerpc-unknown-linux-musl" ;;
  powerpc-linux-muslsf)     ZIG_TARGET="powerpc-linux-musl";     GOARCH=ppc;   GOARM=; GO386=; GOMIPS=; RUST_TARGET="" ;;
  powerpc64-linux-musl)     ZIG_TARGET="powerpc64-linux-musl";   GOARCH=ppc64; GOARM=; GO386=; GOMIPS=; RUST_TARGET="powerpc64-unknown-linux-musl" ;;
  powerpc64le-linux-musl)   ZIG_TARGET="powerpc64le-linux-musl"; GOARCH=ppc64le; GOARM=; GO386=; GOMIPS=; RUST_TARGET="powerpc64le-unknown-linux-musl" ;;
  powerpcle-linux-musl)     ZIG_TARGET="powerpcle-linux-musl";   GOARCH=ppcle; GOARM=; GO386=; GOMIPS=; RUST_TARGET="" ;;
  powerpcle-linux-muslsf)   ZIG_TARGET="powerpcle-linux-musl";   GOARCH=ppcle; GOARM=; GO386=; GOMIPS=; RUST_TARGET="" ;;
  s390x-linux-musl)         ZIG_TARGET="s390x-linux-musl";       GOARCH=s390x; GOARM=; GO386=; GOMIPS=; RUST_TARGET="s390x-unknown-linux-musl" ;;
  mips-linux-musl)          ZIG_TARGET="mips-linux-musl";        GOARCH=mips;  GOARM=; GO386=; GOMIPS=hardfloat; RUST_TARGET="mips-unknown-linux-musl" ;;
  mips-linux-muslsf)        ZIG_TARGET="mips-linux-muslsf";      GOARCH=mips;  GOARM=; GO386=; GOMIPS=softfloat; RUST_TARGET="mips-unknown-linux-musl" ;;
  mipsel-linux-musl)        ZIG_TARGET="mipsel-linux-musl";      GOARCH=mipsle;GOARM=; GO386=; GOMIPS=hardfloat; RUST_TARGET="mipsel-unknown-linux-musl" ;;
  mipsel-linux-muslsf)      ZIG_TARGET="mipsel-linux-muslsf";    GOARCH=mipsle;GOARM=; GO386=; GOMIPS=softfloat; RUST_TARGET="mipsel-unknown-linux-musl" ;;
  mips64-linux-musl)        ZIG_TARGET="mips64-linux-musl";      GOARCH=mips64;GOARM=; GO386=; GOMIPS=hardfloat; RUST_TARGET="mips64-unknown-linux-muslabi64" ;;
  mips64-linux-muslsf)      ZIG_TARGET="mips64-linux-muslsf";    GOARCH=mips64;GOARM=; GO386=; GOMIPS=softfloat; RUST_TARGET="" ;;
  mips64el-linux-musl)      ZIG_TARGET="mips64el-linux-musl";    GOARCH=mips64le;GOARM=;GO386=; GOMIPS=hardfloat; RUST_TARGET="mips64el-unknown-linux-muslabi64" ;;
  mips64el-linux-muslsf)    ZIG_TARGET="mips64el-linux-muslsf";  GOARCH=mips64le;GOARM=;GO386=; GOMIPS=softfloat; RUST_TARGET="" ;;
  *) die "unsupported target: $TARGET (add mapping in scripts/build-one.sh)" ;;
esac

export GOARCH GOARM GO386 GOMIPS

ensure_zig() {
  if have zig; then return 0; fi
  local ZVER="${ZIG_VERSION:-0.14.0}"
  local ZDIR="$ROOT/.cache/zig"
  local ZTGZ="zig-linux-x86_64-${ZVER}.tar.xz"
  mkdir -p "$ZDIR"
  if [ ! -x "$ZDIR/zig-linux-x86_64-${ZVER}/zig" ]; then
    log "downloading zig $ZVER"
    curl -fsSL -o "$ZDIR/$ZTGZ" "https://ziglang.org/download/${ZVER}/$ZTGZ"
    tar -C "$ZDIR" -xf "$ZDIR/$ZTGZ"
  fi
  export PATH="$ZDIR/zig-linux-x86_64-${ZVER}:$PATH"
}

ensure_rust_target() {
  need cargo
  need rustup
  if ! rustup target add "$RUST_TARGET"; then
    rustup target add --toolchain "${RUSTUP_TOOLCHAIN:-stable}" "$RUST_TARGET" \
      || die "rustup target add failed for $RUST_TARGET"
  fi
  rustup target list --installed | grep -qx "$RUST_TARGET" \
    || die "rust target $RUST_TARGET is not installed"
}

build_go_static() {
  need go
  local repo tag pkg
  repo="$(python3 -c "import json,sys; print(json.loads(sys.argv[1])['source']['repo'])" "$TOOL_JSON")"
  tag="$(python3 -c "import json,sys; t=json.loads(sys.argv[1]); print(t['source'].get('tag','').replace('\${version}',t.get('version','')))" "$TOOL_JSON")"
  case "$TOOL" in
    runsc) pkg="./runsc" ;;
    doggo) pkg="./cmd/doggo" ;;
    *) pkg="." ;;
  esac
  local src="$WORK/src"
  rm -rf "$src"
  log "cloning $repo ($tag)"
  git clone --depth 1 --branch "$tag" "$repo" "$src"
  cd "$src"
  export CGO_ENABLED=0 GOOS=linux GOARCH="$GOARCH"
  if [ -n "${GOARM:-}" ]; then export GOARM="$GOARM"; else unset GOARM 2>/dev/null || true; fi
  if [ -n "${GO386:-}" ]; then export GO386="$GO386"; else unset GO386 2>/dev/null || true; fi
  if [ -n "${GOMIPS:-}" ]; then export GOMIPS="$GOMIPS"; else unset GOMIPS 2>/dev/null || true; fi
  go build -trimpath -ldflags='-s -w -buildid=' -o "$DIST/$TOOL" "$pkg"
}

build_rust_musl() {
  [ -n "${RUST_TARGET:-}" ] || die "rust-musl target mapping not available for $TARGET"
  local repo tag
  repo="$(python3 -c "import json,sys; print(json.loads(sys.argv[1])['source']['repo'])" "$TOOL_JSON")"
  tag="$(python3 -c "import json,sys; t=json.loads(sys.argv[1]); print(t['source'].get('tag','').replace('\${version}',t.get('version','')))" "$TOOL_JSON")"
  local src="$WORK/src"
  rm -rf "$src"
  log "cloning $repo ($tag)"
  git clone --depth 1 --branch "$tag" "$repo" "$src"
  cd "$src"

  # Repos with rust-toolchain.toml pin a toolchain; the target must be added
  # to that exact toolchain, not to `stable` or the default `none`.
  local pinned=""
  if [ -f rust-toolchain.toml ]; then
    pinned="$(sed -n 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' rust-toolchain.toml | head -n 1)"
  elif [ -f rust-toolchain ]; then
    pinned="$(head -n 1 rust-toolchain | tr -d '\r')"
  fi
  if [ -n "$pinned" ]; then
    log "using pinned rust toolchain $pinned"
    export RUSTUP_TOOLCHAIN="$pinned"
  fi
  ensure_rust_target

  if [ "$RUST_TARGET" != "x86_64-unknown-linux-musl" ] || [ "$(uname -m)" != "x86_64" ]; then
    ensure_zig
    local cccc="$WORK/cc.sh"
    cat > "$cccc" <<SH
#!/usr/bin/env bash
set -eu
args=()
for a in "\$@"; do
  case "\$a" in
    --target=*|-target=*) continue ;;
    -V|-qversion) echo "zig cc $ZIG_TARGET"; exit 0 ;;
  esac
  args+=("\$a")
done
exec zig cc -target "$ZIG_TARGET" "\${args[@]}"
SH
    chmod +x "$cccc"

    local lld
    lld="$(command -v rust-lld || true)"
    if [ -z "$lld" ]; then
      local sysroot host
      sysroot="$(rustc --print sysroot)"
      host="$(rustc -vV | sed -n 's/^host: //p')"
      lld="$sysroot/lib/rustlib/$host/bin/rust-lld"
    fi
    [ -x "$lld" ] || die "rust-lld not found (needed to link $RUST_TARGET)"
    local linker="$WORK/linker.sh"
    cat > "$linker" <<SH
#!/usr/bin/env bash
set -eu
args=()
for a in "\$@"; do
  case "\$a" in
    -Wl,*)
      IFS=',' read -r -a parts <<< "\${a#-Wl,}"
      for part in "\${parts[@]}"; do args+=("\$part"); done
      ;;
    -nostartfiles|-nodefaultlibs) continue ;;
    *) args+=("\$a") ;;
  esac
done
exec "$lld" -flavor gnu "\${args[@]}"
SH
    chmod +x "$linker"

    local envvar="CARGO_TARGET_$(echo "$RUST_TARGET" | tr '[:lower:]-' '[:upper:]_')_LINKER"
    export "$envvar=$linker"
    local ccvar="CC_$(echo "$RUST_TARGET" | tr '-' '_')"
    export "$ccvar=$cccc"
    local cxxvar="CXX_$(echo "$RUST_TARGET" | tr '-' '_')"
    export "$cxxvar=$cccc"
  fi
  export RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+crt-static"
  cargo build --release --target "$RUST_TARGET" --locked 2>/dev/null || cargo build --release --target "$RUST_TARGET"
  local bin
  bin="$(find "target/$RUST_TARGET/release" -maxdepth 1 -type f -executable -name "$TOOL" | head -n1)"
  if [ -z "$bin" ]; then
    bin="$(find "target/$RUST_TARGET/release" -maxdepth 1 -type f -executable ! -name '*.so' ! -name '*-*' | head -n1)"
  fi
  [ -n "$bin" ] || die "could not locate built binary for $TOOL"
  cp "$bin" "$DIST/$TOOL"
}

build_repackage() {
  log "repackage strategy for $TOOL (version=$VERSION, target=$TARGET)"
  mkdir -p "$DIST"
  case "$TOOL" in
    zig)
      local arch_os
      case "$TARGET" in
        x86_64-linux-musl) arch_os="x86_64-linux" ;;
        aarch64-linux-musl) arch_os="aarch64-linux" ;;
        i486-linux-musl|i686-linux-musl) arch_os="x86-linux" ;;
        armv7-linux-musleabihf|armv7-linux-musleabi|armv6-linux-musleabihf|armv6-linux-musleabi|armv5-linux-musleabihf|armv5-linux-musleabi) arch_os="arm-linux" ;;
        riscv64-linux-musl) arch_os="riscv64-linux" ;;
        powerpc64le-linux-musl) arch_os="powerpc64le-linux" ;;
        *) die "zig repackage unsupported target $TARGET (use zig source build or add mapping)" ;;
      esac
      local url="https://ziglang.org/download/${VERSION}/zig-${arch_os}-${VERSION}.tar.xz"
      local tmp="$WORK/zig.tar.xz"
      curl -fsSL -o "$tmp" "$url"
      tar -C "$WORK" -xf "$tmp"
      cp "$WORK/zig-${arch_os}-${VERSION}/zig" "$DIST/zig"
      ;;
    go)
      local arch
      case "$TARGET" in
        x86_64-linux-musl) arch="amd64" ;;
        aarch64-linux-musl) arch="arm64" ;;
        i486-linux-musl|i686-linux-musl) arch="386" ;;
        armv7-linux-musleabihf|armv7-linux-musleabi|armv6-linux-musleabihf|armv6-linux-musleabi|armv5-linux-musleabihf|armv5-linux-musleabi) arch="armv6l" ;;
        riscv64-linux-musl) arch="riscv64" ;;
        loongarch64-linux-musl) arch="loong64" ;;
        powerpc64le-linux-musl) arch="ppc64le" ;;
        s390x-linux-musl) arch="s390x" ;;
        mips-linux-musl|mips-linux-muslsf) arch="mips" ;;
        mipsel-linux-musl|mipsel-linux-muslsf) arch="mipsle" ;;
        mips64-linux-musl|mips64-linux-muslsf) arch="mips64" ;;
        mips64el-linux-musl|mips64el-linux-muslsf) arch="mips64le" ;;
        *) die "go repackage unsupported target $TARGET (upstream may not provide this arch)" ;;
      esac
      local url="https://go.dev/dl/go${VERSION}.linux-${arch}.tar.gz"
      local tmp="$WORK/go.tgz"
      curl -fsSL -o "$tmp" "$url"
      mkdir -p "$DIST/go-${VERSION}"
      tar -C "$DIST/go-${VERSION}" --strip-components=1 -xf "$tmp"
      cp "$DIST/go-${VERSION}/bin/go" "$DIST/go"
      cp "$DIST/go-${VERSION}/bin/gofmt" "$DIST/gofmt"
      ;;
    rustup-init)
      local rtarget
      case "$TARGET" in
        x86_64-linux-musl) rtarget="x86_64-unknown-linux-musl" ;;
        aarch64-linux-musl) rtarget="aarch64-unknown-linux-musl" ;;
        armv7-linux-musleabihf) rtarget="armv7-unknown-linux-musleabihf" ;;
        armv7-linux-musleabi) rtarget="armv7-unknown-linux-musleabi" ;;
        i686-linux-musl) rtarget="i686-unknown-linux-musl" ;;
        powerpc64le-linux-musl) rtarget="powerpc64le-unknown-linux-musl" ;;
        riscv64-linux-musl) rtarget="riscv64gc-unknown-linux-musl" ;;
        loongarch64-linux-musl) rtarget="loongarch64-unknown-linux-musl" ;;
        s390x-linux-musl) rtarget="s390x-unknown-linux-musl" ;;
        *) die "rustup-init unsupported target $TARGET (upstream may not provide this arch)" ;;
      esac
      curl -fsSL -o "$DIST/rustup-init" "https://static.rust-lang.org/rustup/dist/${rtarget}/rustup-init"
      chmod +x "$DIST/rustup-init"
      ;;
    runsc)
      local arch
      case "$TARGET" in
        x86_64-linux-musl) arch="x86_64" ;;
        aarch64-linux-musl) arch="aarch64" ;;
        *) die "runsc repackage unsupported target $TARGET (official tarballs: x86_64/aarch64)" ;;
      esac
      local url="https://github.com/gvisor/gvisor/releases/download/release-${VERSION}/gvisor-${arch}.tar.bz2"
      local tmp="$WORK/gvisor-${arch}.tar.bz2"
      curl -fsSL -o "$tmp" "$url"
      rm -rf "$WORK/runsc-pkg" && mkdir -p "$WORK/runsc-pkg"
      tar -C "$WORK/runsc-pkg" -xjf "$tmp" runsc
      cp "$WORK/runsc-pkg/runsc" "$DIST/runsc"
      ;;
    adb)
      if [ "$TARGET" != "x86_64-linux-musl" ]; then
        die "adb repackage currently supported only for x86_64-linux-musl"
      fi
      need unzip
      local tmp="$WORK/platform-tools.zip"
      curl -fsSL -o "$tmp" "https://dl.google.com/android/repository/platform-tools-latest-linux.zip"
      rm -rf "$WORK/pt" && mkdir -p "$WORK/pt"
      unzip -q "$tmp" -d "$WORK/pt"
      cp "$WORK/pt/platform-tools/adb" "$DIST/adb"
      ;;
    *) die "repackage not implemented for $TOOL" ;;
  esac
}

build_c_zig() {
  ensure_zig
  local url
  url="$(python3 -c "import json,sys; t=json.loads(sys.argv[1]); print(t['source'].get('url','').replace('\${version}',t.get('version','')))" "$TOOL_JSON")"
  [ -n "$url" ] || die "no source url for $TOOL and no recipes/$TOOL/build.sh"
  local archive="$WORK/src-archive"
  curl -fsSL -o "$archive" "$url"
  rm -rf "$WORK/src" && mkdir -p "$WORK/src"
  tar -C "$WORK/src" --strip-components=1 -xf "$archive" 2>/dev/null || tar -C "$WORK/src" -xf "$archive"
  cd "$WORK/src"
  export CC="zig cc -target $ZIG_TARGET"
  export CXX="zig c++ -target $ZIG_TARGET"
  export AR="zig ar"
  export RANLIB="zig ranlib"
  export CFLAGS="${CFLAGS:-} -O2"
  export LDFLAGS="${LDFLAGS:-} -static"
  if [ -x "$ROOT/recipes/$TOOL/build.sh" ]; then
    log "using recipe override recipes/$TOOL/build.sh"
    export TOOL VERSION TARGET ZIG_TARGET DIST WORK ROOT
    bash "$ROOT/recipes/$TOOL/build.sh"
    return 0
  fi
  if [ -f configure ]; then
    if ! ./configure --disable-shared --enable-static --host="$ZIG_TARGET" \
        > "$WORK/configure.log" 2>&1; then
      tail -n 40 "$WORK/configure.log" >&2 || true
      die "configure failed for $TOOL (see $WORK/configure.log)"
    fi
  fi
  [ -f Makefile ] || die "configure did not produce a Makefile for $TOOL"
  make -j"$(nproc 2>/dev/null || echo 4)" || make -j1
  local bin
  bin="$(find . -type f -executable -name "$TOOL" | head -n1)"
  [ -n "$bin" ] || bin="$(find . -type f -executable -name "${TOOL}*" | grep -v '\.sh$' | head -n1)"
  [ -n "$bin" ] || die "built binary not found for $TOOL; add recipes/$TOOL/build.sh"
  cp "$bin" "$DIST/$TOOL"
}

case "$STRATEGY" in
  go-static) build_go_static ;;
  rust-musl) build_rust_musl ;;
  repackage-official|repackage-or-aosp) build_repackage ;;
  zig-cc-musl) build_c_zig ;;
  alias-to-uv) log "pip is an alias to uv; skipping (install uv instead)"; exit 0 ;;
  *) die "unsupported strategy: $STRATEGY (add handler or recipe override)" ;;
esac

if [ -f "$DIST/$TOOL" ]; then
  chmod +x "$DIST/$TOOL" || true
  log "built: $DIST/$TOOL"
  file "$DIST/$TOOL" || true
  ls -lh "$DIST/$TOOL" || true
else
  log "no single-file output for $TOOL (may be a repackaged toolchain dir)"
fi
