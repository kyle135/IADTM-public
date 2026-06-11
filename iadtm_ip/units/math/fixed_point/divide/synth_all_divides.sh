#!/usr/bin/env bash
# synth_all_divides.sh
#
# Synthesises all divider architectures targeting Nangate45
# and reports per-module area and critical-path delay.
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
YOSYS_TIMEOUT_SEC=${YOSYS_TIMEOUT_SEC:-180}

mkdir -p synth_results

# ------------------------------------------------------------------
# Divider definitions
# ------------------------------------------------------------------
declare -a NAMES=(
  "restoring_divide"
  "non_restoring_divide"
  "radix4_srt_divide"
  "newton_raphson_divide"
  "goldschmidt_divide"
  "digit_recurrence_divide"
  "divide"
)

declare -A FILES
FILES[restoring_divide]="restoring_divide.sv"
FILES[non_restoring_divide]="non_restoring_divide.sv"
FILES[radix4_srt_divide]="radix4_srt_divide.sv"
FILES[newton_raphson_divide]="newton_raphson_divide.sv"
FILES[goldschmidt_divide]="goldschmidt_divide.sv"
FILES[digit_recurrence_divide]="digit_recurrence_divide.sv"
FILES[divide]="divide.sv"

echo "================================================================"
echo "  Yosys Synthesis — Nangate45 — D=${D}-bit dividers"
echo "================================================================"

SUMMARY_FILE="synth_results/synth_summary.txt"
cat > "$SUMMARY_FILE" <<EOF
================================================================
  Yosys Synthesis Summary — Nangate45 45nm — D=${D} bits
  $(date)
================================================================
Module                       Cells  Area(um^2)   Timing(ps)  Status
---------------------------------------------------------------------
EOF

for MOD in "${NAMES[@]}"; do
  LOG="synth_results/${MOD}.log"
  RTL_FILE="${FILES[$MOD]}"

  set +e
  timeout "${YOSYS_TIMEOUT_SEC}" "$YOSYS" -p "
    read_verilog -sv ${HDL}/${RTL_FILE};
    chparam -set D ${D} ${MOD};
    synth -top ${MOD} -flatten;
    dfflibmap -liberty ${LIB};
    abc -liberty ${LIB} -script +strash;dc2;map;topo;stime;
    stat -liberty ${LIB};
  " > "$LOG" 2>&1
  RC=$?
  set -e

  if [[ $RC -eq 0 ]]; then
    AREA=$(grep "Chip area for module" "$LOG" | awk '{print $NF}' | tail -1 || true)
    CELLS=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$LOG" | awk '{print $1}' | head -1 || true)
    if [[ -z "$CELLS" ]]; then
      CELLS=$(grep "ABC RESULTS:.*cells:" "$LOG" | awk '{sum += $NF} END {print sum}' || true)
    fi
    DELAY=$(grep "WireLoad" "$LOG" | grep "Delay =" | grep -o 'Delay = *[0-9.]*' | awk '{print $NF}' | head -1 || true)

    [[ -z "$AREA" ]] && AREA="N/A"
    [[ -z "$CELLS" ]] && CELLS="N/A"
    [[ -z "$DELAY" ]] && DELAY="N/A"

    printf "  %-24s %6s  %11s  %10s  %s\n" "$MOD" "$CELLS" "$AREA" "$DELAY" "OK"
    printf "%-28s  %6s  %11s  %10s  %s\n" "$MOD" "$CELLS" "$AREA" "$DELAY" "OK" >> "$SUMMARY_FILE"
  elif [[ $RC -eq 124 ]]; then
    printf "  %-24s %6s  %11s  %10s  %s\n" "$MOD" "-" "-" "-" "TIMEOUT"
    printf "%-28s  %6s  %11s  %10s  %s\n" "$MOD" "-" "-" "-" "TIMEOUT" >> "$SUMMARY_FILE"
  else
    printf "  %-24s %6s  %11s  %10s  %s\n" "$MOD" "-" "-" "-" "FAIL"
    printf "%-28s  %6s  %11s  %10s  %s\n" "$MOD" "-" "-" "-" "FAIL" >> "$SUMMARY_FILE"
  fi
done

echo "" >> "$SUMMARY_FILE"
echo "Notes:" >> "$SUMMARY_FILE"
echo "  TIMEOUT limit : ${YOSYS_TIMEOUT_SEC}s (override with YOSYS_TIMEOUT_SEC=<sec>)" >> "$SUMMARY_FILE"
echo "  Library : Nangate45 NangateOpenCellLibrary_typical.lib" >> "$SUMMARY_FILE"
echo "  Tool    : $(${YOSYS} --version 2>&1 | head -1)" >> "$SUMMARY_FILE"
echo "  D       : ${D} bits" >> "$SUMMARY_FILE"
echo "  Cells   : total standard cells after ABC technology mapping" >> "$SUMMARY_FILE"
echo "  Area    : chip area in um^2 (Nangate45 45nm node)" >> "$SUMMARY_FILE"
echo "  Delay   : critical-path arrival time in ps via ABC stime" >> "$SUMMARY_FILE"

echo ""
echo "Full logs in synth_results/"
echo "Summary written to ${SUMMARY_FILE}"
cat "$SUMMARY_FILE"
