#!/bin/sh
# bins.sh - POSIX installer/TUI for dustLinux/bins releases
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

WORKDIR=""
STTY_SAVED=""
TUI_ACTIVE=""

cleanup() {
    if [ -n "${WORKDIR:-}" ] && [ -d "$WORKDIR" ]; then
        rm -rf "$WORKDIR"
    fi
    if [ -n "${STTY_SAVED:-}" ]; then
        if [ -t 0 ]; then
            stty "$STTY_SAVED" 2>/dev/null || true
        else
            stty "$STTY_SAVED" </dev/tty 2>/dev/null || true
        fi
    fi
    if [ -n "${TUI_ACTIVE:-}" ]; then
        printf '\033[0m\033[?25h\033[?1049l' 2>/dev/null || true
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
  bins.sh                                 # TUI (kconfig-style)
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

Examples:
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh
  curl -fsSL https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- install --all
  wget -qO- https://raw.githubusercontent.com/dustLinux/bins/master/bins.sh | sh -s -- --target aarch64-linux-musl install ripgrep jq
EOF
}

# ----------------------- TUI (POSIX, kconfig-like) -----------------------
# Navigation:
#   Up/Down      move cursor (items + bottom button row)
#   Left/Right   switch bottom button (Select / Next)
#   Space/Enter  toggle item; on bottom row Enter activates button
#   q            quit

tui_has_tty() {
    if [ -t 0 ] && [ -t 1 ]; then
        return 0
    fi
    # when piped (curl ... | sh), try /dev/tty
    if [ -r /dev/tty ] && [ -w /dev/tty ]; then
        return 0
    fi
    return 1
}

tui_read_key() {
    if [ -t 0 ]; then
        _k="$(dd bs=1 count=1 2>/dev/null)" || return 1
    else
        _k="$(dd bs=1 count=1 < /dev/tty 2>/dev/null)" || return 1
    fi
    case "$_k" in
        "$(printf '\033')")
            _k2="$(dd bs=1 count=1 2>/dev/null)" || { echo "other"; return 0; }
            if [ "$_k2" = "[" ]; then
                _k3="$(dd bs=1 count=1 2>/dev/null)" || { echo "other"; return 0; }
                case "$_k3" in
                    A) echo up ;;
                    B) echo down ;;
                    C) echo right ;;
                    D) echo left ;;
                    *) echo other ;;
                esac
            else
                echo other
            fi
            ;;
        "$(printf '\n')"| "$(printf '\r')") echo enter ;;
        " ") echo space ;;
        q|Q) echo quit ;;
        k) echo up ;;
        j) echo down ;;
        h) echo left ;;
        l) echo right ;;
        *) echo other ;;
    esac
}

tui_is_selected() {
    _name="$1"
    _sel_file="$2"
    grep -Fx -- "$_name" "$_sel_file" >/dev/null 2>&1
}

tui_toggle() {
    _name="$1"
    _sel_file="$2"
    if tui_is_selected "$_name" "$_sel_file"; then
        _tmpf="$WORKDIR/sel.tmp"
        grep -Fvx -- "$_name" "$_sel_file" > "$_tmpf" 2>/dev/null || true
        mv "$_tmpf" "$_sel_file"
    else
        printf '%s\n' "$_name" >> "$_sel_file"
    fi
}

tui_draw() {
    _target="$1"
    _tag="$2"
    _tools_file="$3"
    _sel_file="$4"
    _cursor="$5"
    _btn="$6"
    _n="$7"

    printf '\033[H'
    printf '\033[2K\r\033[1m  bins installer\033[0m  (repo: %s)\n' "$REPO"
    printf '\033[2K\r  target: %s   release: %s\n' "$_target" "${_tag:-<none>}"
    printf '\033[2K\r  install dir: %s\n' "$INSTALL_DIR"
    printf '\033[2K\r\n'
    printf '\033[2K\r  Up/Down: move  Space/Enter: toggle  Left/Right: buttons  q: quit\n'
    printf '\033[2K\r\n'

    _i=0
    while IFS= read -r _name; do
        [ -n "$_name" ] || continue
        if tui_is_selected "$_name" "$_sel_file"; then
            _mark="x"
        else
            _mark=" "
        fi
        if [ "$_cursor" -eq "$_i" ]; then
            printf '\033[2K\r\033[7m> [%s] %-30s\033[0m\n' "$_mark" "$_name"
        else
            printf '\033[2K\r  [%s] %-30s\n' "$_mark" "$_name"
        fi
        _i=$((_i + 1))
    done < "$_tools_file"

    printf '\033[2K\r\n'
    _sel_label=" Select "
    _next_label=" Next "
    if [ "$_cursor" -eq "$_n" ] && [ "$_btn" -eq 0 ]; then
        _sel_draw="$(printf '\033[7m[%s]\033[0m' "$_sel_label")"
    else
        _sel_draw="$(printf '[%s]' "$_sel_label")"
    fi
    if [ "$_cursor" -eq "$_n" ] && [ "$_btn" -eq 1 ]; then
        _next_draw="$(printf '\033[7m[%s]\033[0m' "$_next_label")"
    else
        _next_draw="$(printf '[%s]' "$_next_label")"
    fi
    printf '\033[2K\r    %s    %s\n' "$_sel_draw" "$_next_draw"
    printf '\033[2K\r\n'
    printf '\033[2K\r  Tip: Select toggles current item. Next installs selected items.\n'
    printf '\033[J'
}

tui_count_selected() {
    _sel_file="$1"
    if [ ! -f "$_sel_file" ]; then
        echo 0
        return
    fi
    _c="$(grep -c -v '^[[:space:]]*$' "$_sel_file" 2>/dev/null || true)"
    printf '%s
' "${_c:-0}"
}

tui_name_at() {
    _tools_file="$1"
    _idx="$2"
    _i=0
    while IFS= read -r _name; do
        [ -n "$_name" ] || continue
        if [ "$_i" -eq "$_idx" ]; then
            printf '%s\n' "$_name"
            return 0
        fi
        _i=$((_i + 1))
    done < "$_tools_file"
    return 1
}

tui_run() {
    _target="$1"
    _tag="$2"
    _bindir="$3"

    if ! tui_has_tty; then
        log "No TTY detected; falling back to CLI mode."
        cli_list "$_target" "$_tag"
        printf '\nEnter tool names to install (space-separated), or empty to cancel: ' >&2
        _line=""
        if [ -r /dev/tty ]; then
            if ! IFS= read -r _line < /dev/tty; then
                exit 0
            fi
        else
            if ! IFS= read -r _line; then
                exit 0
            fi
        fi
        [ -n "$_line" ] || exit 0
        # shellcheck disable=SC2086
        cli_install "$_target" "$_tag" "$_bindir" $_line
        return
    fi

    _tools_file="$WORKDIR/tools.list"
    _sel_file="$WORKDIR/selected.list"
    : > "$_sel_file"
    default_tools > "$_tools_file"

    _n=0
    while IFS= read -r _name; do
        [ -n "$_name" ] || continue
        _n=$((_n + 1))
    done < "$_tools_file"

    _cursor=0
    _btn=0

    if [ -t 0 ]; then
        STTY_SAVED="$(stty -g 2>/dev/null || true)"
        stty -icanon -echo min 1 time 0 2>/dev/null || true
    else
        STTY_SAVED="$(stty -g </dev/tty 2>/dev/null || true)"
        stty -icanon -echo min 1 time 0 </dev/tty 2>/dev/null || true
    fi
    TUI_ACTIVE=1
    printf '\033[?1049h\033[?25l'

    while :; do
        tui_draw "$_target" "$_tag" "$_tools_file" "$_sel_file" "$_cursor" "$_btn" "$_n"
        _key="$(tui_read_key)" || _key="quit"

        case "$_key" in
            up)
                if [ "$_cursor" -gt 0 ]; then _cursor=$((_cursor - 1)); fi
                ;;
            down)
                if [ "$_cursor" -lt "$_n" ]; then _cursor=$((_cursor + 1)); fi
                ;;
            left)
                if [ "$_cursor" -eq "$_n" ] && [ "$_btn" -gt 0 ]; then _btn=$((_btn - 1)); fi
                ;;
            right)
                if [ "$_cursor" -eq "$_n" ] && [ "$_btn" -lt 1 ]; then _btn=$((_btn + 1)); fi
                ;;
            space|enter)
                if [ "$_cursor" -lt "$_n" ]; then
                    _cur_name="$(tui_name_at "$_tools_file" "$_cursor" 2>/dev/null || true)"
                    if [ -n "${_cur_name:-}" ]; then
                        if [ "$_key" = "space" ]; then
                            tui_toggle "$_cur_name" "$_sel_file"
                        else
                            # Enter on item: toggle too (kconfig-like friendly)
                            tui_toggle "$_cur_name" "$_sel_file"
                        fi
                    fi
                else
                    # Bottom buttons
                    if [ "$_btn" -eq 0 ]; then
                        # Select button: toggle currently highlighted item (or last item)
                        _idx="$((_n - 1))"
                        if [ "$_idx" -ge 0 ]; then
                            _cur_name="$(tui_name_at "$_tools_file" "$_idx" 2>/dev/null || true)"
                            [ -n "${_cur_name:-}" ] && tui_toggle "$_cur_name" "$_sel_file"
                        fi
                    else
                        # Next
                        break
                    fi
                fi
                ;;
            quit)
                stty "$STTY_SAVED" 2>/dev/null || true
                printf '\033[0m\033[?25h\033[?1049l'
                TUI_ACTIVE=""
                STTY_SAVED=""
                log "Cancelled."
                exit 0
                ;;
            *) ;;
        esac
    done

    stty "$STTY_SAVED" 2>/dev/null || true
    printf '\033[0m\033[?25h\033[?1049l'
    TUI_ACTIVE=""
    STTY_SAVED=""

    _count="$(tui_count_selected "$_sel_file")"
    if [ "${_count:-0}" -eq 0 ]; then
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