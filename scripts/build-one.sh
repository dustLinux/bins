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
  x86_64-linux-musl)  ZIG_TARGET="x86_64-linux-musl";  GOARCH=amd64; GOARM=; RUST_TARGET="x86_64-unknown-linux-musl" ;;
  aarch64-linux-musl) ZIG_TARGET="aarch64-linux-musl"; GOARCH=arm64; GOARM=; RUST_TARGET="aarch64-unknown-linux-musl" ;;
  armv7-linux-musleabihf) ZIG_TARGET="arm-linux-musleabihf"; GOARCH=arm; GOARM=7; RUST_TARGET="armv7-unknown-linux-musleabihf" ;;
  *) die "unsupported target: $TARGET" ;;
esac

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
  rustup target add "$RUST_TARGET" >/dev/null 2>&1 || true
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
  if [ -n "$GOARM" ]; then export GOARM="$GOARM"; else unset GOARM 2>/dev/null || true; fi
  go build -trimpath -ldflags='-s -w -buildid=' -o "$DIST/$TOOL" "$pkg"
}

build_rust_musl() {
  ensure_rust_target
  local repo tag
  repo="$(python3 -c "import json,sys; print(json.loads(sys.argv[1])['source']['repo'])" "$TOOL_JSON")"
  tag="$(python3 -c "import json,sys; t=json.loads(sys.argv[1]); print(t['source'].get('tag','').replace('\${version}',t.get('version','')))" "$TOOL_JSON")"
  local src="$WORK/src"
  rm -rf "$src"
  log "cloning $repo ($tag)"
  git clone --depth 1 --branch "$tag" "$repo" "$src"
  cd "$src"
  if [ "$RUST_TARGET" != "x86_64-unknown-linux-musl" ] || [ "$(uname -m)" != "x86_64" ]; then
    ensure_zig
    local linker="$WORK/linker.sh"
    cat > "$linker" <<SH
#!/usr/bin/env bash
exec zig cc -target $ZIG_TARGET "\$@"
SH
    chmod +x "$linker"
    local envvar="CARGO_TARGET_$(echo "$RUST_TARGET" | tr '[:lower:]-' '[:upper:]_')_LINKER"
    export "$envvar=$linker"
    local ccvar="CC_$(echo "$RUST_TARGET" | tr '-' '_')"
    export "$ccvar=$linker"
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
        *) die "zig repackage unsupported target $TARGET" ;;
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
        *) die "go repackage unsupported target $TARGET" ;;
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
        *) die "rustup-init unsupported target $TARGET" ;;
      esac
      curl -fsSL -o "$DIST/rustup-init" "https://static.rust-lang.org/rustup/dist/${rtarget}/rustup-init"
      chmod +x "$DIST/rustup-init"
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
  if [ -x "$ROOT/recipes/$TOOL/build.sh" ]; then
    log "using recipe override recipes/$TOOL/build.sh"
    export TOOL VERSION TARGET ZIG_TARGET DIST WORK ROOT
    bash "$ROOT/recipes/$TOOL/build.sh"
    return 0
  fi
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
  if [ -f configure ]; then
    ./configure --disable-shared --enable-static 2>/dev/null || ./configure --disable-shared 2>/dev/null || ./configure 2>/dev/null || true
  fi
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
