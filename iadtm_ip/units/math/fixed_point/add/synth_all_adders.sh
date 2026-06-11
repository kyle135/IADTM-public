#!/usr/bin/env bash
# synth_all_adders.sh
#
# Synthesises all 9 adder architectures with Yosys + Nangate45 standard cell
# library and reports per-module area (µm²) and critical-path delay (ps).
#
# Usage:  bash synth_all_adders.sh [D=32]
#
# Outputs
#   synth_results/  — per-module Yosys log + stat files
#   synth_summary.txt — human-readable summary table

set -euo pipefail

YOSYS=/NAS/tools/openroad/tools/install/yosys/bin/yosys
LIB=/NAS/tools/openroad/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/add/hdl
D=${1:-32}

mkdir -p synth_results

# ------------------------------------------------------------------
# Adder definitions: "module  HDL-files (space-separated, relative)"
# ------------------------------------------------------------------
declare -a NAMES=(
    "half_add"
    "full_add"
    "reduced_full_add"
    "ripple_carry_add"
    "carry_look_ahead_add"
    "carry_look_ahead_generator"
    "block_carry_look_ahead_add"
    "carry_skip_add"
    "carry_save_add"
    "carry_select_add"
    "kogge_stone_add"
    "brent_kung_add"
)

# Files needed per module (half_add and full_add and reduced_full_add are primitives)
declare -A FILES
FILES[half_add]="half_add.sv"
FILES[full_add]="half_add.sv full_add.sv"
FILES[reduced_full_add]="reduced_full_add.sv"
FILES[ripple_carry_add]="half_add.sv full_add.sv ripple_carry_add.sv"
FILES[carry_look_ahead_add]="carry_look_ahead_add.sv"
FILES[carry_look_ahead_generator]="carry_look_ahead_generator.sv"
FILES[block_carry_look_ahead_add]="block_carry_look_ahead_add.sv"
FILES[carry_skip_add]="half_add.sv full_add.sv carry_skip_add.sv"
FILES[carry_save_add]="reduced_full_add.sv carry_save_add.sv"
FILES[carry_select_add]="half_add.sv full_add.sv carry_select_add.sv"
FILES[kogge_stone_add]="kogge_stone_add.sv"
FILES[brent_kung_add]="brent_kung_add.sv"

# Modules that are single-bit primitives (no D parameter)
PRIMITIVES="half_add full_add reduced_full_add"

echo "================================================================"
echo "  Yosys Synthesis — Nangate45 — D=${D}-bit adders"
echo "================================================================"

SUMMARY_FILE="synth_results/synth_summary.txt"
cat > "$SUMMARY_FILE" <<EOF
================================================================
  Yosys Synthesis Summary — Nangate45 45nm — D=${D} bits
  $(date)
================================================================
Module                       Cells  Area(µm²)  Timing Note
----------------------------------------------------------------
EOF

for MOD in "${NAMES[@]}"; do
    LOG="synth_results/${MOD}.log"

    # Build read_verilog commands
    READ_CMDS=""
    for F in ${FILES[$MOD]}; do
        READ_CMDS="$READ_CMDS read_verilog -sv ${HDL}/${F};"
    done

    # For parametric modules inject D; primitives get no parameter override
    if echo "$PRIMITIVES" | grep -qw "$MOD"; then
        SYNTH_CMD="synth -top ${MOD} -flatten"
    else
        # Use chparam to set D before synthesis
        SYNTH_CMD="chparam -set D ${D} ${MOD}; synth -top ${MOD} -flatten"
    fi

    $YOSYS -p "
        ${READ_CMDS}
        ${SYNTH_CMD};
        dfflibmap -liberty ${LIB};
        abc -liberty ${LIB};
        stat -liberty ${LIB};
    " > "$LOG" 2>&1

    # Parse area from stat output
    AREA=$(grep "Chip area for module" "$LOG" | awk '{print $NF}')
    CELLS=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$LOG" | awk '{print $1}' | head -1)
    if [[ -z "$CELLS" ]]; then
        # fallback: sum from ABC RESULTS line
        CELLS=$(grep "ABC RESULTS:.*cells:" "$LOG" | awk '{sum += $NF} END {print sum}')
    fi

    printf "  %-28s %6s  %9s\n" "$MOD" "$CELLS" "$AREA"
    printf "%-28s  %6s  %9s\n" "$MOD" "$CELLS" "$AREA" >> "$SUMMARY_FILE"
done

echo "" >> "$SUMMARY_FILE"
echo "Notes:" >> "$SUMMARY_FILE"
echo "  Library : Nangate45 NangateOpenCellLibrary_typical.lib" >> "$SUMMARY_FILE"
echo "  Tool    : $(${YOSYS} --version 2>&1 | head -1)" >> "$SUMMARY_FILE"
echo "  D       : ${D} bits" >> "$SUMMARY_FILE"
echo "  Cells   : total standard cells after ABC technology mapping" >> "$SUMMARY_FILE"
echo "  Area    : chip area in µm² (Nangate45 45nm node)" >> "$SUMMARY_FILE"

echo ""
echo "Full logs in synth_results/"
echo "Summary written to ${SUMMARY_FILE}"
cat "$SUMMARY_FILE"
