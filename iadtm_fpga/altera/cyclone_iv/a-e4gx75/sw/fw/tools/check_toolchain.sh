#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SW_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

PREFIX=${CROSS_PREFIX:-}
if [[ -z "$PREFIX" ]]; then
  for candidate in mips-linux-gnu- mipsel-linux-gnu- mips64-linux-gnu- mips64el-linux-gnu- mips-elf- "${MIPS_ELF_HOME:-/NAS/tools/mips-elf}/bin/mips-elf-"; do
    if command -v "${candidate}gcc" >/dev/null 2>&1; then
      PREFIX="$candidate"
      break
    fi
  done
fi

if [[ -z "$PREFIX" ]]; then
  echo "[sw] ERROR: no MIPS cross-compiler found (expected a mips*-linux-gnu-gcc or mips-elf-gcc toolchain)." >&2
  echo "[sw] Run: $SW_DIR/tools/install_toolchain.sh" >&2
  exit 1
fi

for t in gcc objcopy objdump readelf; do
  if ! command -v "${PREFIX}${t}" >/dev/null 2>&1; then
    echo "[sw] ERROR: missing tool ${PREFIX}${t}" >&2
    exit 1
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  echo "[sw] ERROR: missing python3" >&2
  exit 1
fi

echo "[sw] CROSS_PREFIX=${PREFIX}"
"${PREFIX}gcc" --version | head -n 1
echo "[sw] toolchain check passed"
