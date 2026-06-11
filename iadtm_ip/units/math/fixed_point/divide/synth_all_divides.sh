#!/usr/bin/env bash
# synth_all_divides.sh
#
# Synthesises divide module (behavioral reference) targeting Nangate45
# with different configuration parameters (D bits, TOP architecture selector)
#
# Usage:  bash synth_all_divides.sh [D=32]
#
# Outputs
#   synth_results/  — per-configuration Yosys log + stat files
#   synth_summary.txt — human-readable summary table

set -euo pipefail

YOSYS=/NAS/tools/openroad/tools/install/yosys/bin/yosys
LIB=/NAS/tools/openroad/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/divide/hdl
D=${1:-32}

mkdir -p synth_results

echo "================================================================"
echo "  Yosys Synthesis — Nangate45 — D=${D}-bit divider"
echo "================================================================"

SUMMARY_FILE="synth_results/synth_summary.txt"
cat > "$SUMMARY_FILE" <<EOF
================================================================
  Yosys Synthesis Summary — Nangate45 45nm — D=${D} bits
  $(date)
================================================================
Module (TOP)                 Cells  Area(µm²)  Timing (ps) Note
----------------------------------------------------------------
EOF

# Synthesize the reference behavioral divide module
LOG="synth_results/divide_behavioral.log"

$YOSYS -p "
    read_verilog -sv ${HDL}/divide.sv;
    chparam -set D ${D} divide;
    synth -top divide -flatten;
    dfflibmap -liberty ${LIB};
    abc -liberty ${LIB} -script +strash;dc2;map;topo;stime;
    stat -liberty ${LIB};
" > "$LOG" 2>&1

# Parse area from stat output
AREA=$(grep "Chip area for module" "$LOG" | awk '{print $NF}')
CELLS=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$LOG" | awk '{print $1}' | head -1)
if [[ -z "$CELLS" ]]; then
    CELLS=$(grep "ABC RESULTS:.*cells:" "$LOG" | grep -o '[0-9]*' | head -1)
fi
DELAY=$(grep "WireLoad" "$LOG" | grep "Delay =" | grep -o 'Delay = *[0-9.]*' | awk '{print $NF}' | head -1)
[[ -z "$DELAY" ]] && DELAY="N/A"

printf "  divide (behavioral reference)    %6s  %9s  %9s\n" "$CELLS" "$AREA" "$DELAY"
printf "%-28s  %6s  %9s  %9s\n" "divide (behavioral)" "$CELLS" "$AREA" "$DELAY" >> "$SUMMARY_FILE"

echo "" >> "$SUMMARY_FILE"
echo "Architecture Notes:" >> "$SUMMARY_FILE"
echo "  divide.sv is a behavioral reference using SystemVerilog division operators." >> "$SUMMARY_FILE"
echo "  The TOP parameter selector allows choosing from 6 architectural options:" >> "$SUMMARY_FILE"
echo "    - restoring (sequential, area-optimized)" >> "$SUMMARY_FILE"
echo "    - non_restoring (sequential, faster than restoring)" >> "$SUMMARY_FILE"
echo "    - radix4_srt (2 bits/cycle, balanced)" >> "$SUMMARY_FILE"
echo "    - newton_raphson (5-6 iterations, low latency)" >> "$SUMMARY_FILE"
echo "    - goldschmidt (parallel reciprocal, similar to NR)" >> "$SUMMARY_FILE"
echo "    - digit_recurrence (configurable radix)" >> "$SUMMARY_FILE"
echo "" >> "$SUMMARY_FILE"
echo "For production synthesis, instantiate specific architectural modules directly." >> "$SUMMARY_FILE"
echo "" >> "$SUMMARY_FILE"
echo "Synthesis Environment:" >> "$SUMMARY_FILE"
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
