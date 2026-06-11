#!/usr/bin/env bash
# synth_all_comparators.sh
#
# Synthesises all 3 comparator architectures with Yosys + Nangate45 standard
# cell library and reports per-module area (µm²) and critical-path delay (ps).
#
# Usage:  bash synth_all_comparators.sh [D=32]
#
# Outputs
#   synth_results/  — per-module Yosys log + stat files
#   synth_summary.txt — human-readable summary table

set -euo pipefail

YOSYS=/NAS/tools/openroad/tools/install/yosys/bin/yosys
LIB=/NAS/tools/openroad/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/compare/hdl
ADD_HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/add/hdl
D=${1:-32}

mkdir -p synth_results

# ------------------------------------------------------------------
# Comparator definitions
# ------------------------------------------------------------------
declare -a NAMES=(
    "behavioral_compare"
    "subtraction_compare"
    "parallel_prefix_compare"
)

# Files needed per module
declare -A FILES
FILES[behavioral_compare]="behavioral_compare.sv"
FILES[subtraction_compare]="subtraction_compare.sv block_carry_look_ahead_add.sv"
FILES[parallel_prefix_compare]="parallel_prefix_compare.sv"

echo "================================================================"
echo "  Yosys Synthesis — Nangate45 — D=${D}-bit comparators"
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
        if [[ "$F" == "block_carry_look_ahead_add.sv" ]]; then
            READ_CMDS="$READ_CMDS read_verilog -sv ${ADD_HDL}/${F};"
        else
            READ_CMDS="$READ_CMDS read_verilog -sv ${HDL}/${F};"
        fi
    done

    $YOSYS -p "
        ${READ_CMDS}
        chparam -set D ${D} ${MOD};
        synth -top ${MOD} -flatten;
        dfflibmap -liberty ${LIB};
        abc -liberty ${LIB} -script +strash;dc2;map;topo;stime;
        stat -liberty ${LIB};
    " > "$LOG" 2>&1

    # Parse area from stat output
    AREA=$(grep "Chip area for module" "$LOG" | awk '{print $NF}')
    CELLS=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$LOG" | awk '{print $1}' | head -1)
    if [[ -z "$CELLS" ]]; then
        # fallback: sum from ABC RESULTS line
        CELLS=$(grep "ABC RESULTS:.*cells:" "$LOG" | awk '{sum += $NF} END {print sum}')
    fi
    DELAY=$(grep "WireLoad" "$LOG" | grep "Delay =" | grep -o 'Delay = *[0-9.]*' | awk '{print $NF}' | head -1)
    [[ -z "$DELAY" ]] && DELAY="N/A"

    printf "  %-28s %6s  %9s  %9s\n" "$MOD" "$CELLS" "$AREA" "$DELAY"
    printf "%-28s  %6s  %9s  %9s\n" "$MOD" "$CELLS" "$AREA" "$DELAY" >> "$SUMMARY_FILE"
done

echo "" >> "$SUMMARY_FILE"
echo "Notes:" >> "$SUMMARY_FILE"
echo "  Library : Nangate45 NangateOpenCellLibrary_typical.lib" >> "$SUMMARY_FILE"
echo "  Tool    : $(${YOSYS} --version 2>&1 | head -1)" >> "$SUMMARY_FILE"
echo "  D       : ${D} bits" >> "$SUMMARY_FILE"
echo "  Cells   : total standard cells after ABC technology mapping" >> "$SUMMARY_FILE"
echo "  Area    : chip area in µm² (Nangate45 45nm node)" >> "$SUMMARY_FILE"
echo "  Delay   : critical-path arrival time in ps via ABC stime" >> "$SUMMARY_FILE"

echo ""
echo "Full logs in synth_results/"
echo "Summary written to ${SUMMARY_FILE}"
cat "$SUMMARY_FILE"
