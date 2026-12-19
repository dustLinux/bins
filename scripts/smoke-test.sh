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
    x86_64-linux-musl|x86_64-linux-muslx32) qemu="" ;;
    i486-linux-musl|i686-linux-musl) qemu="qemu-i386-static" ;;
    aarch64-linux-musl) qemu="qemu-aarch64-static" ;;
    aarch64_be-linux-musl) qemu="qemu-aarch64_be-static" ;;
    armv7-linux-musleabihf|armv7-linux-musleabi|armv6-linux-musleabihf|armv6-linux-musleabi|armv5-linux-musleabihf|armv5-linux-musleabi) qemu="qemu-arm-static" ;;
    armeb-linux-musleabihf|armeb-linux-musleabi) qemu="qemu-armeb-static" ;;
    riscv64-linux-musl) qemu="qemu-riscv64-static" ;;
    riscv32-linux-musl) qemu="qemu-riscv32-static" ;;
    loongarch64-linux-musl) qemu="qemu-loongarch64-static" ;;
    powerpc-linux-musl|powerpc-linux-muslsf) qemu="qemu-ppc-static" ;;
    powerpc64-linux-musl) qemu="qemu-ppc64-static" ;;
    powerpc64le-linux-musl) qemu="qemu-ppc64le-static" ;;
    powerpcle-linux-musl|powerpcle-linux-muslsf) qemu="qemu-ppcle-static" ;;
    s390x-linux-musl) qemu="qemu-s390x-static" ;;
    mips-linux-musl|mips-linux-muslsf) qemu="qemu-mips-static" ;;
    mipsel-linux-musl|mipsel-linux-muslsf) qemu="qemu-mipsel-static" ;;
    mips64-linux-musl|mips64-linux-muslsf) qemu="qemu-mips64-static" ;;
    mips64el-linux-musl|mips64el-linux-muslsf) qemu="qemu-mips64el-static" ;;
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
