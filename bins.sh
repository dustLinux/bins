#!/bin/sh
# bins.sh - POSIX installer for dustLinux/bins releases
# TUI: uses dialog (downloaded to tmpdir if missing). CLI: install/list.
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh
#   sh bins.sh install ripgrep jq
#   sh bins.sh --target aarch64-linux-musl install --all

set -eu

REPO="${BINS_REPO:-dustLinux/bins}"
INSTALL_DIR="${BINS_INSTALL_DIR:-$HOME/.local/bin}"
TMPDIR_BASE="${TMPDIR:-/tmp}"
BINS_TAG="${BINS_TAG:-}"
BINS_TARGET="${BINS_TARGET:-}"
BINS_DIALOG_URL="${BINS_DIALOG_URL:-}"

WORKDIR=""
DIALOG_BIN=""

cleanup() {
    if [ -n "${WORKDIR:-}" ] && [ -d "$WORKDIR" ]; then
        rm -rf "$WORKDIR"
    fi
}
trap cleanup EXIT INT TERM

log() { printf '%s\n' "$*" >&2; }
die() { log "error: $*"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

make_workdir() {
    if have mktemp; then
        WORKDIR="$(mktemp -d "$TMPDIR_BASE/bins.XXXXXX" 2>/dev/null || mktemp -d 2>/dev/null || true)"
    fi
    if [ -z "${WORKDIR:-}" ]; then
        WORKDIR="$TMPDIR_BASE/bins.$$"
        mkdir -p "$WORKDIR"
    fi
}

need_downloader() {
    if have curl; then echo curl; return 0; fi
    if have wget; then echo wget; return 0; fi
    die "need curl or wget"
}

download() {
    _url="$1"
    _out="$2"
    _dl="$(need_downloader)"
    if [ "$_dl" = "curl" ]; then
        curl -fsSL --retry 3 -o "$_out" "$_url"
    else
        wget -q -O "$_out" "$_url"
    fi
}

detect_target() {
    _os="$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')"
    _arch="$(uname -m 2>/dev/null)"
    [ "$_os" = "linux" ] || die "only Linux is supported (got $_os)"
    case "$_arch" in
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
        ppc64le|powerpc64le|ppc64el) echo "powerpc64le-linux-musl" ;;
        ppcsle|ppcle|powerpcle) echo "powerpcle-linux-musl" ;;
        s390x) echo "s390x-linux-musl" ;;
        mips) echo "mips-linux-musl" ;;
        mipsel|mipsle) echo "mipsel-linux-musl" ;;
        mips64) echo "mips64-linux-musl" ;;
        mips64el|mips64le) echo "mips64el-linux-musl" ;;
        *) die "unsupported arch: $_arch (set BINS_TARGET manually)" ;;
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
    _url="https://api.github.com/repos/${REPO}/releases/latest"
    _json="$WORKDIR/release.json"
    if ! download "$_url" "$_json" 2>/dev/null; then
        return 1
    fi
    _tag="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_json" | head -n 1)"
    if [ -n "$_tag" ]; then
        printf '%s\n' "$_tag"
        return 0
    fi
    if have python3; then
        python3 - "$_json" <<'PY' 2>/dev/null || true
import json,sys
try:
    j=json.load(open(sys.argv[1]))
    print(j.get('tag_name',''))
except Exception:
    pass
PY
        return 0
    fi
    return 1
}

asset_url_for() {
    _tool="$1"
    _target="$2"
    _tag="$3"
    printf '%s\n' "https://github.com/${REPO}/releases/download/${_tag}/${_tool}-${_target}.tar.gz"
}

install_one() {
    _tool="$1"
    _target="$2"
    _tag="$3"
    _bindir="$4"
    mkdir -p "$_bindir"
    _url="$(asset_url_for "$_tool" "$_target" "$_tag")"
    _tmp="$WORKDIR/${_tool}.tar.gz"
    _extract="$WORKDIR/extract-${_tool}"
    log "[install] $_tool ($_target)"
    if ! download "$_url" "$_tmp"; then
        log "[skip] $_tool: download failed"
        return 1
    fi
    rm -rf "$_extract"
    mkdir -p "$_extract"
    if ! (gzip -dc "$_tmp" | tar -C "$_extract" -xf -) 2>/dev/null; then
        if ! tar -C "$_extract" -xf "$_tmp" 2>/dev/null; then
            log "[skip] $_tool: archive extract failed"
            return 1
        fi
    fi
    _bin="$(find "$_extract" -type f -name "$_tool" 2>/dev/null | head -n 1 || true)"
    if [ -z "$_bin" ]; then
        _bin="$(find "$_extract" -type f 2>/dev/null | head -n 1 || true)"
    fi
    if [ -z "$_bin" ]; then
        log "[skip] $_tool: binary not found in archive"
        return 1
    fi
    _bname="$(basename "$_bin")"
    cp "$_bin" "$_bindir/$_bname"
    chmod 0755 "$_bindir/$_bname" 2>/dev/null || true
    if [ "$_bname" != "$_tool" ]; then
        cp "$_bin" "$_bindir/$_tool" 2>/dev/null || true
        chmod 0755 "$_bindir/$_tool" 2>/dev/null || true
    fi
    log "[ok] $_tool -> $_bindir/$_tool"
    return 0
}

cli_list() {
    _target="$1"
    _tag="$2"
    printf 'repo: %s\n' "$REPO"
    printf 'release: %s\n' "${_tag:-<none found>}"
    printf 'target: %s\n' "$_target"
    printf 'install dir: %s\n' "$INSTALL_DIR"
    printf '\nAvailable (baseline):\n'
    default_tools | while IFS= read -r _t; do
        [ -n "$_t" ] || continue
        printf '  - %s\n' "$_t"
    done
}

cli_install() {
    _target="$1"
    _tag="$2"
    _bindir="$3"
    shift 3
    if [ -z "$_tag" ]; then
        die "no release tag found. Create a release (tag v*) first, or set BINS_TAG."
    fi
    _ok=0
    _fail=0
    for _t in "$@"; do
        if install_one "$_t" "$_target" "$_tag" "$_bindir"; then
            _ok=$((_ok + 1))
        else
            _fail=$((_fail + 1))
        fi
    done
    log "done: ok=$_ok fail=$_fail"
    [ "$_fail" -eq 0 ]
}

usage() {
    cat <<'EOF'
Usage:
  bins.sh                                 # TUI (dialog)
  bins.sh list                            # list tools / config
  bins.sh install <tool...>               # install specific tools
  bins.sh install --all                   # install baseline tools
  bins.sh --target <target> install --all # install for specific target

Options:
  --target <target>   Override detected target (musl)
  --tag <tag>         Release tag (default: latest)
  --dir <dir>         Install dir (default: ~/.local/bin)

Env:
  BINS_REPO=dustLinux/bins
  BINS_INSTALL_DIR=$HOME/.local/bin
  BINS_TAG=vX.Y.Z
  BINS_TARGET=<musl-target>
  BINS_DIALOG_URL=<url-to-dialog-binary-or-tar.gz>  # optional override

Examples:
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- install --all
  wget -qO- https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- --target aarch64-linux-musl install ripgrep jq
EOF
}

# ----------------------- dialog bootstrap -----------------------

dialog_try_use() {
    _bin="$1"
    if [ -n "$_bin" ] && [ -x "$_bin" ]; then
        DIALOG_BIN="$_bin"
        return 0
    fi
    return 1
}

dialog_download_to_tmp() {
    _target="$1"
    _dest="$WORKDIR/dialog"

    # 1) explicit URL
    if [ -n "${BINS_DIALOG_URL:-}" ]; then
        _tmp="$WORKDIR/dialog.dl"
        if download "$BINS_DIALOG_URL" "$_tmp" 2>/dev/null; then
            if (gzip -dc "$_tmp" | tar -C "$WORKDIR" -xf -) 2>/dev/null; then
                _found="$(find "$WORKDIR" -type f -name 'dialog' 2>/dev/null | head -n 1 || true)"
                if [ -n "$_found" ]; then
                    cp "$_found" "$_dest" 2>/dev/null || true
                    chmod 0755 "$_dest" 2>/dev/null || true
                fi
            else
                cp "$_tmp" "$_dest" 2>/dev/null || true
                chmod 0755 "$_dest" 2>/dev/null || true
            fi
            if dialog_try_use "$_dest"; then return 0; fi
        fi
    fi

    # 2) self-hosted in bins releases (when a 'dialog' tool asset exists)
    _urls=""
    if [ -n "${BINS_TAG:-}" ]; then
        _urls="https://github.com/${REPO}/releases/download/${BINS_TAG}/dialog-${_target}.tar.gz"
    fi
    _urls="$_urls https://github.com/${REPO}/releases/latest/download/dialog-${_target}.tar.gz"

    for _url in $_urls; do
        [ -n "$_url" ] || continue
        _tmp="$WORKDIR/dialog.asset"
        _ex="$WORKDIR/dlg-ex"
        rm -rf "$_ex" "$_tmp" 2>/dev/null || true
        mkdir -p "$_ex"
        if download "$_url" "$_tmp" 2>/dev/null; then
            if (gzip -dc "$_tmp" | tar -C "$_ex" -xf -) 2>/dev/null || tar -C "$_ex" -xf "$_tmp" 2>/dev/null; then
                _found="$(find "$_ex" -type f -name 'dialog' 2>/dev/null | head -n 1 || true)"
                if [ -n "$_found" ]; then
                    cp "$_found" "$_dest" 2>/dev/null || true
                    chmod 0755 "$_dest" 2>/dev/null || true
                    if dialog_try_use "$_dest"; then return 0; fi
                fi
            fi
            # maybe raw binary
            cp "$_tmp" "$_dest" 2>/dev/null || true
            chmod 0755 "$_dest" 2>/dev/null || true
            if dialog_try_use "$_dest"; then return 0; fi
        fi
    done

    return 1
}

ensure_dialog() {
    _target="$1"
    if have dialog; then
        DIALOG_BIN="$(command -v dialog)"
        return 0
    fi
    if dialog_download_to_tmp "$_target"; then
        return 0
    fi
    return 1
}

# ----------------------- TUI (dialog) -----------------------

mark_for() {
    _name="$1"
    _sel_file="$2"
    if grep -Fx -- "$_name" "$_sel_file" >/dev/null 2>&1; then
        printf '%s' "on"
    else
        printf '%s' "off"
    fi
}

selected_list() {
    _sel_file="$1"
    if [ -f "$_sel_file" ]; then
        grep -v '^[[:space:]]*$' "$_sel_file" 2>/dev/null || true
    fi
}

tui_dialog() {
    _target="$1"
    _tag="$2"
    _bindir="$3"

    _tools_file="$WORKDIR/tools.list"
    _sel_file="$WORKDIR/selected.list"
    : > "$_sel_file"
    default_tools > "$_tools_file"

    _default_item="ripgrep"

    while :; do
        # Build checklist args: tag item status
        set --
        while IFS= read -r _name; do
            [ -n "$_name" ] || continue
            _status="$(mark_for "$_name" "$_sel_file")"
            set -- "$@" "$_name" "$_name" "$_status"
        done < "$_tools_file"

        _out="$WORKDIR/dialog.out"
        _rc=0

        # Two visible buttons: Select (OK) and Next (Extra). No Cancel button.
        # - Arrow keys move in list; Space toggles; Tab switches buttons.
        # - Enter on [Select] keeps current choices and stays in dialog.
        # - Enter on [Next] proceeds to install.
        if [ -t 0 ]; then
            "$DIALOG_BIN" \
                --clear \
                --title "bins installer" \
                --ok-label "Select" \
                --extra-button --extra-label "Next" \
                --no-cancel \
                --default-item "$_default_item" \
                --checklist "Target: ${_target}\nRelease: ${_tag:-<none>}\nInstall dir: ${_bindir}\n\nArrows: move  Space: toggle  Tab: switch buttons\n[Select] = save selection, [Next] = install" \
                22 78 14 \
                "$@" 2> "$_out" || _rc=$?
        else
            "$DIALOG_BIN" \
                --clear \
                --title "bins installer" \
                --ok-label "Select" \
                --extra-button --extra-label "Next" \
                --no-cancel \
                --default-item "$_default_item" \
                --checklist "Target: ${_target}\nRelease: ${_tag:-<none>}\nInstall dir: ${_bindir}\n\nArrows: move  Space: toggle  Tab: switch buttons\n[Select] = save selection, [Next] = install" \
                22 78 14 \
                "$@" </dev/tty 2> "$_out" || _rc=$?
        fi

        _raw="$(cat "$_out" 2>/dev/null || true)"

        # dialog returns quoted tags like: "ripgrep" "jq"
        # normalize to one per line
        : > "$_sel_file"
        if [ -n "$_raw" ]; then
            # strip quotes, split by whitespace
            for _tok in $_raw; do
                _tok="${_tok%\"}"
                _tok="${_tok#\"}"
                _tok="${_tok%\'}"
                _tok="${_tok#\'}"
                [ -n "$_tok" ] && printf '%s\n' "$_tok" >> "$_sel_file"
            done
        fi

        # keep focus on first selected if any
        _first="$(selected_list "$_sel_file" | head -n 1 || true)"
        [ -n "$_first" ] && _default_item="$_first"

        case "$_rc" in
            0)
                # Select: selection saved in _sel_file; stay in dialog
                ;;
            3)
                # Next: proceed
                break
                ;;
            1|255)
                clear 2>/dev/null || true
                log "Cancelled."
                exit 0
                ;;
            *)
                clear 2>/dev/null || true
                log "Cancelled."
                exit 0
                ;;
        esac
    done

    clear 2>/dev/null || true

    _count="$(grep -c -v '^[[:space:]]*$' "$_sel_file" 2>/dev/null || true)"
    _count="${_count:-0}"
    if [ "$_count" -eq 0 ]; then
        log "No tools selected."
        exit 0
    fi

    log "Installing $_count tool(s) to $_bindir..."
    set --
    while IFS= read -r _name; do
        [ -n "$_name" ] || continue
        set -- "$@" "$_name"
    done < "$_sel_file"

    cli_install "$_target" "$_tag" "$_bindir" "$@"
}

# ----------------------- TUI fallback (plain CLI prompt) -----------------------

tui_plain() {
    _target="$1"
    _tag="$2"
    _bindir="$3"
    cli_list "$_target" "$_tag"
    printf '\nEnter tool names to install (space-separated), or empty to cancel: ' >&2
    _line=""
    if [ -r /dev/tty ]; then
        IFS= read -r _line < /dev/tty || exit 0
    else
        IFS= read -r _line || exit 0
    fi
    [ -n "$_line" ] || exit 0
    # shellcheck disable=SC2086
    cli_install "$_target" "$_tag" "$_bindir" $_line
}

tui_run() {
    _target="$1"
    _tag="$2"
    _bindir="$3"

    if ensure_dialog "$_target"; then
        tui_dialog "$_target" "$_tag" "$_bindir"
        return
    fi

    log "dialog not found and auto-download failed; falling back to plain CLI prompt."
    log "Tip: install dialog, or set BINS_DIALOG_URL to a static dialog binary/archive."
    tui_plain "$_target" "$_tag" "$_bindir"
}

# ----------------------- main -----------------------

main() {
    make_workdir

    _cmd="tui"
    _target="$BINS_TARGET"
    _tag="$BINS_TAG"
    _dir="$INSTALL_DIR"

    while [ $# -gt 0 ]; do
        case "$1" in
            --target) [ $# -ge 2 ] || die "--target requires a value"; _target="$2"; shift 2 ;;
            --target=*) _target="${1#*=}"; shift ;;
            --tag) [ $# -ge 2 ] || die "--tag requires a value"; _tag="$2"; shift 2 ;;
            --tag=*) _tag="${1#*=}"; shift ;;
            --dir) [ $# -ge 2 ] || die "--dir requires a value"; _dir="$2"; shift 2 ;;
            --dir=*) _dir="${1#*=}"; shift ;;
            -h|--help|help) usage; exit 0 ;;
            --) shift; break ;;
            -*) break ;;
            *) break ;;
        esac
    done

    if [ $# -gt 0 ]; then
        _cmd="$1"
        shift
    fi

    INSTALL_DIR="$_dir"
    [ -n "$_target" ] || _target="$(detect_target)"

    if [ -z "$_tag" ]; then
        _tag="$(api_latest_release 2>/dev/null || true)"
    fi

    case "$_cmd" in
        tui)
            tui_run "$_target" "$_tag" "$INSTALL_DIR"
            ;;
        list|-l|--list)
            cli_list "$_target" "$_tag"
            ;;
        install)
            if [ $# -lt 1 ]; then
                usage
                exit 2
            fi
            if [ "$1" = "--all" ]; then
                shift
                _tools_tmp="$WORKDIR/all.list"
                default_tools > "$_tools_tmp"
                set --
                while IFS= read -r _name; do
                    [ -n "$_name" ] || continue
                    set -- "$@" "$_name"
                done < "$_tools_tmp"
                cli_install "$_target" "$_tag" "$INSTALL_DIR" "$@"
            else
                cli_install "$_target" "$_tag" "$INSTALL_DIR" "$@"
            fi
            ;;
        *)
            usage
            exit 2
            ;;
    esac
}

main "$@"
