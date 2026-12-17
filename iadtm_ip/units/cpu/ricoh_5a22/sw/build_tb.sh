#!/bin/bash
# Author: Kyle D. Gilsdorf
# Build one ricoh_5a22 testbench with Verilator: build_tb.sh <tb_module> [out_dir]
# Compiles every hdl/*.sv plus hvl/<tb_module>.sv; the simulator lands in <out_dir>/sim.
set -euo pipefail
UNIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TB="$1"
OUT="${2:-/tmp/ricoh_5a22_${TB}}"
mkdir -p "$OUT"
cd "$OUT"
rm -rf obj_dir
# $VERILATOR (exported by tools.mk), else the repo's 5.052, else PATH (4.038 on some hosts has no --binary)
VERILATOR="${VERILATOR:-}"
[ -x "$VERILATOR" ] || VERILATOR=/NAS/tools/verilator/5.052/bin/verilator
[ -x "$VERILATOR" ] || VERILATOR=verilator
"$VERILATOR" --binary -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD \
    -sv --timing -j 4 -I"$UNIT_DIR/inc" --top-module "$TB" \
    "$UNIT_DIR"/hdl/*.sv "$UNIT_DIR/hvl/$TB.sv" -o sim > build.log 2>&1 || { grep -E '%Error' -A4 build.log | head -60; exit 1; }
echo "built $OUT/obj_dir/sim"
