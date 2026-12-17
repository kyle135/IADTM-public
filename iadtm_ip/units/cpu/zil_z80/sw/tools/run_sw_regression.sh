#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SW_DIR="$ROOT_DIR/sw"
# Verilator builds the bench into OBJ_DIR; the executable takes the same plusargs.
VERILATOR="${VERILATOR:-$(command -v /NAS/tools/verilator/5.052/bin/verilator || command -v verilator)}"
OBJ_DIR="$ROOT_DIR/obj_dir_z80_sw"
TB_BIN="$OBJ_DIR/Vz80_tb"

PROGRAMS=(main branch_load_store branch_flags branch_corner_cases)

echo "[sw-regress] building testbench"
"$VERILATOR" --binary --timing -sv -Wno-fatal -j "$(nproc)" \
  --top-module z80_tb --Mdir "$OBJ_DIR" -o Vz80_tb \
  "$ROOT_DIR/hdl/z80_pkg.sv" \
  "$ROOT_DIR/hdl/z80_instruction_decode.sv" \
  "$ROOT_DIR/hdl/z80_control_unit.sv" \
  "$ROOT_DIR/hdl/z80_bus_interface.sv" \
  "$ROOT_DIR/hdl/z80_alu.sv" \
  "$ROOT_DIR/hdl/z80_pc_control.sv" \
  "$ROOT_DIR/hdl/z80_register_file.sv" \
  "$ROOT_DIR/hdl/z80_writeback_unit.sv" \
  "$ROOT_DIR/hdl/z80.sv" \
  "$ROOT_DIR/hvl/z80_tb.sv"

for p in "${PROGRAMS[@]}"; do
  echo "[sw-regress] building software image: $p"
  make -C "$SW_DIR" PROGRAM="$p" all

  MEM_INIT="$SW_DIR/out/z80_${p}_mem_init.svh"
  LOG_FILE="$SW_DIR/out/sw_regress_${p}.log"
  echo "[sw-regress] running testbench with: $MEM_INIT"
  "$TB_BIN" +USE_SW_IMAGE +SW_MEM_INIT="$MEM_INIT" | tee "$LOG_FILE"

  if ! grep -q "SW IMAGE TEST PASS" "$LOG_FILE"; then
    echo "[sw-regress] FAIL: missing SW IMAGE TEST PASS marker for $p" >&2
    exit 1
  fi

done

echo "[sw-regress] PASS"
