#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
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

Distributions without a MIPS gcc package (Ubuntu 26.04), or no root:
  build the bare-metal mips-elf toolchain (binutils 2.44, GCC 15.3.0, newlib 4.0.0)
  with /NAS/tools/src/mips-elf/build.sh into /NAS/tools/mips-elf. The Makefiles find
  mips-elf-gcc on PATH or in $MIPS_ELF_HOME/bin (default /NAS/tools/mips-elf).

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
