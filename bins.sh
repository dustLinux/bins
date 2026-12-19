#!/usr/bin/env bash
set -euo pipefail

# bins.sh - install static binaries from the bins repo releases.
# Features:
# - TUI mode via dialog (auto-downloads a static dialog binary to tmpdir if missing)
# - CLI mode (list/install)
# - Detects linux arch and picks matching release asset

REPO="${BINS_REPO:-dustLinux/bins}"
INSTALL_DIR="${BINS_INSTALL_DIR:-$HOME/.local/bin}"
TMPDIR_BASE="${TMPDIR:-/tmp}"
WORKDIR="$(mktemp -d "$TMPDIR_BASE/bins.XXXXXX")"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT

log() { printf '%s\n' "$*" >&2; }
die() { log "error: $*"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

need_downloader() {
  if have curl; then echo curl; return; fi
  if have wget; then echo wget; return; fi
  die "need curl or wget"
}

download() {
  local url="$1" out="$2"
  local dl
  dl="$(need_downloader)"
  if [ "$dl" = "curl" ]; then
    curl -fL --retry 3 -o "$out" "$url"
  else
    wget -O "$out" "$url"
  fi
}

detect_target() {
  local os arch
  os="$(uname -s | tr '[:upper:]' '[:lower:]')"
  arch="$(uname -m)"
  [ "$os" = "linux" ] || die "only Linux is supported (got $os)"
  case "$arch" in
    x86_64|amd64) echo "x86_64-linux-musl" ;;
    x86|i486|i586) echo "i486-linux-musl" ;;
    i686) echo "i686-linux-musl" ;;
    aarch64|arm64) echo "aarch64-linux-musl" ;;
    aarch64_be) echo "aarch64_be-linux-musl" ;;
    armv7l|armv7|armv7hl) echo "armv7-linux-musleabihf" ;;
    armv6l|armv6) echo "armv6-linux-musleabihf" ;;
    armv5l|armv5tel|armel) echo "armv5-linux-musleabi" ;;
    armhf) echo "armv7-linux-musleabihf" ;;
    riscv64) echo "riscv64-linux-musl" ;;
    riscv32) echo "riscv32-linux-musl" ;;
    loongarch64) echo "loongarch64-linux-musl" ;;
    ppc|powerpc) echo "powerpc-linux-musl" ;;
    ppc64|powerpc64) echo "powerpc64-linux-musl" ;;
    ppc64le|powerpc64le) echo "powerpc64le-linux-musl" ;;
    ppc64el) echo "powerpc64le-linux-musl" ;;
    ppcsle|ppcle|powerpcle) echo "powerpcle-linux-musl" ;;
    s390x) echo "s390x-linux-musl" ;;
    mips) echo "mips-linux-musl" ;;
    mipsel|mipsle) echo "mipsel-linux-musl" ;;
    mips64) echo "mips64-linux-musl" ;;
    mips64el|mips64le) echo "mips64el-linux-musl" ;;
    *) die "unsupported arch: $arch (set BINS_TARGET manually)" ;;
  esac
}

default_tools() {
  cat <<'EOF'
ripgrep
fd
fzf
jq
yq
bat
zstd
htop
tmux
curl
busybox
uv
rclone
lazygit
doggo
starship
eza
sqlite3
strace
rsync
socat
pigz
xz
tree
pv
zig
go
rustup-init
runsc
EOF
}

api_latest_release() {
  # prints tag_name
  local url="https://api.github.com/repos/${REPO}/releases/latest"
  local json="$WORKDIR/release.json"
  download "$url" "$json" || return 1
  python3 - "$json" <<'PY'
import json,sys
j=json.load(open(sys.argv[1]))
print(j.get('tag_name',''))
PY
}

asset_url_for() {
  local tool="$1" target="$2" tag="$3"
  # expected asset name from build workflow: <tool>-<target>.tar.gz
  echo "https://github.com/${REPO}/releases/download/${tag}/${tool}-${target}.tar.gz"
}

install_one() {
  local tool="$1" target="$2" tag="$3" bindir="$4"
  mkdir -p "$bindir"
  local url tmp="$WORKDIR/${tool}.tar.gz" extract="$WORKDIR/extract-$tool"
  url="$(asset_url_for "$tool" "$target" "$tag")"
  log "[install] $tool ($target) from $url"
  download "$url" "$tmp" || { log "[skip] $tool: download failed"; return 1; }
  rm -rf "$extract" && mkdir -p "$extract"
  tar -C "$extract" -xzf "$tmp"
  # artifact contains dist/<target>/<tool> or dist/<target>/...
  local bin
  bin="$(find "$extract" -type f -name "$tool" | head -n1 || true)"
  if [ -z "$bin" ]; then
    # some repackaged toolchains may have different names
    bin="$(find "$extract" -type f -executable | head -n1 || true)"
  fi
  [ -n "$bin" ] || { log "[skip] $tool: binary not found in archive"; return 1; }
  install -m 0755 "$bin" "$bindir/$(basename "$bin")"
  # also install common name if different
  if [ "$(basename "$bin")" != "$tool" ]; then
    cp -f "$bin" "$bindir/$tool" && chmod 0755 "$bindir/$tool" || true
  fi
  log "[ok] $tool -> $bindir/$tool"
}

ensure_dialog() {
  if have dialog; then command -v dialog; return 0; fi
  if have whiptail; then command -v whiptail; return 0; fi

  local target="$1" dialog_bin="$WORKDIR/dialog"
  log "dialog not found; downloading dialog to tmpdir..."

  # 1) Explicit URL override (raw binary or .tar.gz containing a 'dialog' binary)
  if [ -n "${BINS_DIALOG_URL:-}" ]; then
    local tmp="$WORKDIR/dialog-dl"
    if download "$BINS_DIALOG_URL" "$tmp" 2>/dev/null; then
      if tar -C "$WORKDIR" -xzf "$tmp" 2>/dev/null; then
        local found
        found="$(find "$WORKDIR" -maxdepth 3 -type f -name 'dialog' 2>/dev/null | head -n1 || true)"
        [ -n "$found" ] && cp "$found" "$dialog_bin"
      else
        cp "$tmp" "$dialog_bin"
      fi
      chmod +x "$dialog_bin" 2>/dev/null || true
      if [ -x "$dialog_bin" ]; then echo "$dialog_bin"; return 0; fi
    fi
  fi

  # 2) Try from this repo's own releases (when dialog is packaged as a tool)
  local tag="${BINS_TAG:-}"
  local urls=()
  if [ -n "$tag" ]; then
    urls+=("https://github.com/${REPO}/releases/download/${tag}/dialog-${target}.tar.gz")
  fi
  urls+=("https://github.com/${REPO}/releases/latest/download/dialog-${target}.tar.gz")

  local url
  for url in "${urls[@]}"; do
    local tmp="$WORKDIR/dialog-asset.tar.gz" ex="$WORKDIR/dlg-ex"
    rm -rf "$ex" "$tmp"; mkdir -p "$ex"
    if download "$url" "$tmp" 2>/dev/null; then
      if tar -C "$ex" -xzf "$tmp" 2>/dev/null; then
        local found
        found="$(find "$ex" -type f -name 'dialog' | head -n1 || true)"
        if [ -n "$found" ]; then
          cp "$found" "$dialog_bin"
          chmod +x "$dialog_bin"
          echo "$dialog_bin"
          return 0
        fi
      fi
      # maybe a raw binary
      chmod +x "$tmp" 2>/dev/null || true
      if [ -x "$tmp" ] && "$tmp" --version >/dev/null 2>&1; then
        mv "$tmp" "$dialog_bin"
        echo "$dialog_bin"
        return 0
      fi
    fi
  done

  return 1
}

tui() {
  local target="$1" tag="$2" bindir="$3"
  local dlg
  dlg="$(ensure_dialog "$target" 2>/dev/null || true)"
  if [ -z "$dlg" ]; then
    log "dialog/whiptail not available and auto-download failed."
    log "Falling back to interactive CLI. Tip: set BINS_DIALOG_URL to a static dialog binary/archive URL."
    cli_list "$target" "$tag"
    printf '\nEnter tool names to install (space-separated), or empty to cancel: ' >&2
    local line
    read -r line || exit 0
    [ -n "$line" ] || exit 0
    # shellcheck disable=SC2086
    cli_install "$target" "$tag" "$bindir" $line
    return
  fi

  local items=()
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    items+=("$t" "$t" "off")
  done < <(default_tools)

  local choices
  choices=$("$dlg" --checklist "Select tools to install ($target)" 22 76 16 "${items[@]}" 3>&1 1>&2 2>&3) || exit 0
  [ -n "$choices" ] || exit 0
  # choices are quoted names
  eval "set -- $choices"
  cli_install "$target" "$tag" "$bindir" "$@"
}

cli_list() {
  local target="$1" tag="$2"
  echo "repo: $REPO"
  echo "release: ${tag:-<none found>}"
  echo "target: $target"
  echo "install dir: $INSTALL_DIR"
  echo
  echo "Available (manifest baseline):"
  default_tools | sed 's/^/  - /'
}

cli_install() {
  local target="$1" tag="$2" bindir="$3"; shift 3
  [ -n "$tag" ] || die "no release tag found. Create a release (tag v*) first, or set BINS_TAG."
  local t ok=0 fail=0
  for t in "$@"; do
    if install_one "$t" "$target" "$tag" "$bindir"; then ok=$((ok+1)); else fail=$((fail+1)); fi
  done
  log "done: ok=$ok fail=$fail"
  [ "$fail" -eq 0 ]
}

usage() {
  cat <<EOF
Usage:
  $0                                 # TUI (or interactive CLI fallback)
  $0 list                            # list tools / config
  $0 install <tool...>               # install specific tools
  $0 install --all                   # install baseline tools
  $0 --target <target> install --all # install for specific target

Options:
  --target <target>   Override detected target (musl)
  --tag <tag>         Release tag (default: latest)
  --dir <dir>         Install dir (default: ~/.local/bin)

Env:
  BINS_REPO=dustLinux/bins
  BINS_INSTALL_DIR=$HOME/.local/bin
  BINS_TAG=vX.Y.Z
  BINS_TARGET=<musl-target>

Examples:
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | bash
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | bash -s -- install --all
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | bash -s -- --target aarch64-linux-musl install ripgrep jq
EOF
}

main() {
  local cmd="${1:-tui}"
  local target="${BINS_TARGET:-}"
  local tag="${BINS_TAG:-}"

  # parse global flags
  local args=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --target) target="$2"; shift 2 ;;
      --target=*) target="${1#*=}"; shift ;;
      --tag) tag="$2"; shift 2 ;;
      --tag=*) tag="${1#*=}"; shift ;;
      --dir) INSTALL_DIR="$2"; shift 2 ;;
      --dir=*) INSTALL_DIR="${1#*=}"; shift ;;
      -h|--help|help) usage; exit 0 ;;
      *) args+=("$1"); shift ;;
    esac
  done
  set -- "${args[@]:-}"
  cmd="${1:-tui}"

  [ -n "$target" ] || target="$(detect_target)"
  if [ -z "$tag" ]; then
    tag="$(api_latest_release 2>/dev/null || true)"
  fi

  case "$cmd" in
    tui) tui "$target" "$tag" "$INSTALL_DIR" ;;
    list|-l|--list) cli_list "$target" "$tag" ;;
    install)
      shift
      [ $# -gt 0 ] || { usage; exit 2; }
      if [ "${1:-}" = "--all" ]; then
        shift
        mapfile -t tools < <(default_tools)
        cli_install "$target" "$tag" "$INSTALL_DIR" "${tools[@]}"
      else
        cli_install "$target" "$tag" "$INSTALL_DIR" "$@"
      fi
      ;;
    *) usage; exit 2 ;;
  esac
}

main "$@"
