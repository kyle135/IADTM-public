#!/bin/bash
# Author: Kyle D. Gilsdorf
# =============================================================================
# mips32_1x4 synthesis flow: sv2v → yosys
# Run from this script's directory inside WSL
# =============================================================================
set -e
cd "$(dirname "$0")"

SV2V=~/tools/sv2v-Linux/sv2v
IP=$BASE=/mnt/c/Users/KyleGilsdorf/Downloads/IADTM/iadtm_ip/units
BASE=/mnt/c/Users/KyleGilsdorf/Downloads/IADTM/iadtm_ip/units

# ---------------------------------------------------------------------------
# Collect source files:
#   1. All hdl/*.sv under math/ (basic arithmetic building blocks)
#   2. All hdl/*.sv under basic_combinational_logic/bit_wise/
#   3. Explicit cpu + ahb modules (ordered packages → leaves → top)
#   Excludes:
#   - hvl/ (testbench), interface/ dirs
#   - Fragment/non-module files: tlb.sv, processor_status.sv
# ---------------------------------------------------------------------------
MATH_FILES=$(find $BASE/math/fixed_point -path "*/hdl/*.sv" \
    ! -path "*/hvl/*" ! -path "*/interface/*" | sort)

BIT_WISE_FILES=$(find $BASE/basic_combinational_logic/bit_wise -path "*/hdl/*.sv" \
    ! -path "*/hvl/*" ! -path "*/interface/*" | sort)

CPU_FILES=(
    $BASE/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_hdl_pkg.sv
    $BASE/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0_hdl_pkg.sv
    $BASE/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1_hdl_pkg.sv
    $BASE/ahb/ahb_arbiter/hdl/ahb_arbiter.sv
    $BASE/cpu/mips32_1x4/hdl/ahb_decoder.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_add_subtract.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_compare.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_count.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_logical.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_multiply_divide.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_divide.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_multiply.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_fast_add.sv
    $BASE/cpu/mips32_1/alu/hdl/alu_shift.sv
    $BASE/cpu/mips32_1/alu/hdl/alu.sv
    $BASE/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv
    $BASE/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv
    $BASE/cpu/mips32_1/program_counter/hdl/program_counter.sv
    $BASE/cpu/mips32_1/instruction_decoder/hdl/instruction_decoder.sv
    $BASE/cpu/mips32_1/registers/hdl/registers.sv
    $BASE/cpu/mips32_1/data_memory/hdl/data_memory.sv
    $BASE/cpu/mips32_1/instruction_memory/hdl/instruction_memory.sv
    $BASE/cpu/mips32_1/hdl/mips32_1.sv
    $BASE/cpu/mips32_1x4/hdl/mips32_1x4.sv
)

# -----------------------------------------------------------------------------
# Step 1: Convert SystemVerilog → Verilog 2005
# -----------------------------------------------------------------------------
echo "=== sv2v: converting SystemVerilog to Verilog ==="
$SV2V $MATH_FILES $BIT_WISE_FILES "${CPU_FILES[@]}" -w mips32_1x4_sv2v.v
echo "    -> mips32_1x4_sv2v.v ($(wc -l < mips32_1x4_sv2v.v) lines)"

# -----------------------------------------------------------------------------
# Step 2: Yosys synthesis
# -----------------------------------------------------------------------------
echo "=== yosys: synthesizing ==="
yosys -p "
    read_verilog mips32_1x4_sv2v.v;
    hierarchy -check -top mips32_1x4;
    synth -top mips32_1x4;
    stat;
    write_json  mips32_1x4.json;
    write_verilog -noattr mips32_1x4_netlist.v;
" 2>&1 | tee mips32_1x4_yosys.log

echo "=== Done. Outputs: mips32_1x4_netlist.v, mips32_1x4.json, mips32_1x4_yosys.log ==="
