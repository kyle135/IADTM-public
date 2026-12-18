#!/bin/bash
# One run of the axim_xbar bench with chosen SRAM timing.
# usage: scripts/run.sh SEED NOPS [PL0 WL0 PL1 WL1]   (from the unit directory)
#   env: RTL=<hdl dir> (default hdl), BUILD=<dir> (default ./build), REBUILD=1
set -e
SEED=${1:-1}; NOPS=${2:-300}; PL0=${3:-2}; WL0=${4:-0}; PL1=${5:-1}; WL1=${6:-2}
RTL=${RTL:-hdl}
D=${BUILD:-./build}/obj_${PL0}${WL0}${PL1}${WL1}
mkdir -p $(dirname $D)
if [ ! -x $D/sim ] || [ -n "$REBUILD" ]; then
  verilator --binary --timing -j 2 -Wno-fatal -Wno-WIDTH -Wno-UNUSED --top-module axim_xbar_tb \
    -GPL0=$PL0 -GWL0=$WL0 -GPL1=$PL1 -GWL1=$WL1 \
    -Mdir $D -o sim \
    $RTL/axim_xbar_fifo.sv $RTL/axim_xbar_arb.sv $RTL/axim_xbar_decerr.sv $RTL/axim_xbar.sv $RTL/axim_sync_sram.sv \
    hvl/axim_xbar_hvl_pkg.sv hvl/axim_xbar_tb_awq.sv hvl/axim_xbar_tb_master.sv hvl/axim_xbar_tb_sram.sv \
    hvl/axim_xbar_tb_stab.sv hvl/axim_xbar_tb.sv > $D.log 2>&1 \
    || { tail -40 $D.log; exit 1; }
fi
$D/sim +seed=$SEED +nops=$NOPS
