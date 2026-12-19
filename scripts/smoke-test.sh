#!/usr/bin/env bash
set -euo pipefail

BIN="${1:?binary path required}"
TARGET="${2:-x86_64-linux-musl}"

[ -f "$BIN" ] || { echo "missing binary: $BIN" >&2; exit 1; }

echo "[smoke] file: $BIN"
file "$BIN" || true

echo "[smoke] static check"
if command -v ldd >/dev/null 2>&1; then
  if ldd "$BIN" 2>&1 | grep -qiE 'not a dynamic executable|statically linked'; then
    echo "[smoke] OK: static/non-dynamic"
  else
    echo "[smoke] WARN: ldd reports dynamic deps (may be expected for repackaged tools):"
    ldd "$BIN" || true
  fi
fi

run_bin() {
  local qemu=""
  case "$TARGET" in
    x86_64-linux-musl) qemu="" ;;
    aarch64-linux-musl) qemu="qemu-aarch64-static" ;;
    armv7-linux-musleabihf) qemu="qemu-arm-static" ;;
  esac
  if [ -n "$qemu" ]; then
    if command -v "$qemu" >/dev/null 2>&1; then
      "$qemu" "$BIN" "$@"
    else
      echo "[smoke] SKIP runtime: $qemu not installed" >&2
      return 0
    fi
  else
    "$BIN" "$@"
  fi
}

echo "[smoke] runtime check"
run_bin --version 2>/dev/null || run_bin -V 2>/dev/null || run_bin version 2>/dev/null || run_bin --help >/dev/null 2>&1 || echo "[smoke] WARN: no standard version/help flag succeeded"
echo "[smoke] done"
