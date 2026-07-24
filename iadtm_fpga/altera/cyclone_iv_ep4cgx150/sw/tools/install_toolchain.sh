#!/usr/bin/env bash
set -euo pipefail

RUN=0
if [[ "${1:-}" == "--run" ]]; then
  RUN=1
fi

cat <<'MSG'
[sw] mips32_1 toolchain install guidance

Ubuntu/Debian:
  sudo apt-get update
  sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu

RHEL/CentOS/Fedora:
  sudo dnf install -y make python3 gcc-mips64-linux-gnu binutils-mips64-linux-gnu
  # If your distro provides different package names, install any mips*-linux-gnu gcc/binutils toolchain pair.

Verify:
  mips-linux-gnu-gcc --version || mips64-linux-gnu-gcc --version
  mips-linux-gnu-objcopy --version || mips64-linux-gnu-objcopy --version
MSG

if [[ "$RUN" -eq 1 ]]; then
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu
  else
    echo "[sw] ERROR: --run currently supports apt-get systems only." >&2
    exit 1
  fi
fi
