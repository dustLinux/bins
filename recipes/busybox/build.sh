#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/bin:/bin:$PATH"
: "${TOOL:?}" "${ZIG_TARGET:?}" "${DIST:?}" "${WORK:?}"

# BusyBox uses kconfig; generate a default static config first.
make defconfig
sed -i 's/^CONFIG_TC=y/# CONFIG_TC is not set/' .config
printf '\nCONFIG_STATIC=y\n' >> .config
yes '' | make oldconfig >/dev/null 2>&1 || true
make -j"$(nproc 2>/dev/null || echo 4)"
cp busybox "$DIST/$TOOL"
