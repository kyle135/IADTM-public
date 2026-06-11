#!/usr/bin/env bash
# synth_all_multipliers.sh
#
# Synthesizes multiplier architecture variants with Yosys + Nangate45
# and reports cell count, area, and timing.
#
# Usage: bash synth_all_multipliers.sh [D=32]

set -euo pipefail

YOSYS=/NAS/tools/openroad/tools/install/yosys/bin/yosys
LIB=/NAS/tools/openroad/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/multiply/hdl
D=${1:-32}

mkdir -p synth_results

declare -a NAMES=(
  "behavioral_multiply"
  "array_multiplier"
  "shift_add_multiplier"
  "booth_multiplier"
  "wallace_multiplier"
  "dadda_multiplier"
  "karatsuba_multiplier"
  "multiply_behavioral"
  "multiply_array"
  "multiply_shift_add"
  "multiply_booth"
  "multiply_wallace"
  "multiply_dadda"
  "multiply_karatsuba"
)

echo "================================================================"
echo "  Yosys Synthesis - Nangate45 - D=${D}-bit multipliers"
echo "================================================================"

SUMMARY_FILE="synth_results/synth_summary.txt"
cat > "$SUMMARY_FILE" <<EOF
================================================================
  Yosys Synthesis Summary - Nangate45 45nm - D=${D} bits
  $(date)
================================================================
Module                         Cells  Area(um^2)  Timing(ps)
----------------------------------------------------------------
EOF

run_synth() {
  local mod="$1"
  local top="$2"
  local log="$3"
  local chparams="$4"

  $YOSYS -p "
    read_verilog -sv ${HDL}/behavioral_multiply.sv;
    read_verilog -sv ${HDL}/array_multiplier.sv;
    read_verilog -sv ${HDL}/shift_add_multiplier.sv;
    read_verilog -sv ${HDL}/booth_multiplier.sv;
    read_verilog -sv ${HDL}/wallace_multiplier.sv;
    read_verilog -sv ${HDL}/dadda_multiplier.sv;
    read_verilog -sv ${HDL}/karatsuba_multiplier.sv;
    read_verilog -sv ${HDL}/multiply.sv;
    ${chparams}
    synth -top ${top} -flatten;
    dfflibmap -liberty ${LIB};
    abc -liberty ${LIB} -script +strash;dc2;map;topo;stime;
    stat -liberty ${LIB};
  " > "$log" 2>&1

  local area
  local cells
  local delay

    area=$(grep "Chip area for module" "$log" | awk '{print $NF}' | tail -1 || true)
    cells=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$log" | awk '{print $1}' | head -1 || true)
  if [[ -z "$cells" ]]; then
      cells=$(grep "ABC RESULTS:.*cells:" "$log" | awk '{sum += $NF} END {print sum}' || true)
  fi
    delay=$(grep "WireLoad" "$log" | grep "Delay =" | grep -o 'Delay = *[0-9.]*' | awk '{print $NF}' | head -1 || true)

  [[ -z "$area" ]] && area="N/A"
  [[ -z "$cells" ]] && cells="N/A"
  [[ -z "$delay" ]] && delay="N/A"

  printf "  %-28s %6s  %10s  %10s\n" "$mod" "$cells" "$area" "$delay"
  printf "%-30s  %6s  %10s  %10s\n" "$mod" "$cells" "$area" "$delay" >> "$SUMMARY_FILE"
}

# Direct architecture modules
run_synth "behavioral_multiply" "behavioral_multiply" "synth_results/behavioral_multiply.log" "chparam -set D ${D} -set R $((2*D)) behavioral_multiply;"
run_synth "array_multiplier" "array_multiplier" "synth_results/array_multiplier.log" "chparam -set D ${D} -set R $((2*D)) array_multiplier;"
run_synth "shift_add_multiplier" "shift_add_multiplier" "synth_results/shift_add_multiplier.log" "chparam -set D ${D} -set R $((2*D)) shift_add_multiplier;"
run_synth "booth_multiplier" "booth_multiplier" "synth_results/booth_multiplier.log" "chparam -set D ${D} -set R $((2*D)) booth_multiplier;"
run_synth "wallace_multiplier" "wallace_multiplier" "synth_results/wallace_multiplier.log" "chparam -set D ${D} -set R $((2*D)) wallace_multiplier;"
run_synth "dadda_multiplier" "dadda_multiplier" "synth_results/dadda_multiplier.log" "chparam -set D ${D} -set R $((2*D)) dadda_multiplier;"
run_synth "karatsuba_multiplier" "karatsuba_multiplier" "synth_results/karatsuba_multiplier.log" "chparam -set D ${D} -set R $((2*D)) karatsuba_multiplier;"

# Wrapper with TOP selection
run_synth "multiply_behavioral" "multiply" "synth_results/multiply_behavioral.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"behavioral\"\" multiply;"
run_synth "multiply_array" "multiply" "synth_results/multiply_array.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"array\"\" multiply;"
run_synth "multiply_shift_add" "multiply" "synth_results/multiply_shift_add.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"shift_add\"\" multiply;"
run_synth "multiply_booth" "multiply" "synth_results/multiply_booth.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"booth\"\" multiply;"
run_synth "multiply_wallace" "multiply" "synth_results/multiply_wallace.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"wallace\"\" multiply;"
run_synth "multiply_dadda" "multiply" "synth_results/multiply_dadda.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"dadda\"\" multiply;"
run_synth "multiply_karatsuba" "multiply" "synth_results/multiply_karatsuba.log" "chparam -set D ${D} -set R $((2*D)) -set TOP \"\"karatsuba\"\" multiply;"

echo "" >> "$SUMMARY_FILE"
echo "Notes:" >> "$SUMMARY_FILE"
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
