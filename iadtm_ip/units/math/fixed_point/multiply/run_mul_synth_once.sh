#!/usr/bin/env bash
set -euo pipefail

YOSYS=/NAS/tools/openroad/tools/install/yosys/bin/yosys
LIB=/NAS/tools/openroad/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
HDL=$PWD/hdl
D=${1:-32}
R=$((2*D))

mkdir -p synth_results
summary=synth_results/synth_summary.txt
cat > "$summary" <<EOT
================================================================
  Yosys Synthesis Summary - Nangate45 45nm - D=${D} bits
  $(date)
================================================================
Module                         Cells  Area(um^2)  Timing(ps)  Status
---------------------------------------------------------------------
EOT

run_one() {
  name="$1"
  top="$2"
  chp="$3"
  log="synth_results/${name}.log"

  if timeout 180 "$YOSYS" -p "
      read_verilog -sv ${HDL}/behavioral_multiply.sv;
      read_verilog -sv ${HDL}/array_multiplier.sv;
      read_verilog -sv ${HDL}/shift_add_multiplier.sv;
      read_verilog -sv ${HDL}/booth_multiplier.sv;
      read_verilog -sv ${HDL}/wallace_multiplier.sv;
      read_verilog -sv ${HDL}/dadda_multiplier.sv;
      read_verilog -sv ${HDL}/karatsuba_multiplier.sv;
      read_verilog -sv ${HDL}/multiply.sv;
      ${chp}
      synth -top ${top} -flatten;
      dfflibmap -liberty ${LIB};
      abc -liberty ${LIB} -script +strash;dc2;map;topo;stime;
      stat -liberty ${LIB};
    " > "$log" 2>&1; then
    area=$(grep "Chip area for module" "$log" | awk '{print $NF}' | tail -1 || true)
    cells=$(grep -E "^ +[0-9]+ +[0-9.]+ +cells$" "$log" | awk '{print $1}' | head -1 || true)
    if [[ -z "$cells" ]]; then
      cells=$(grep "ABC RESULTS:.*cells:" "$log" | awk '{sum += $NF} END {print sum}' || true)
    fi
    delay=$(grep "WireLoad" "$log" | grep "Delay =" | grep -o 'Delay = *[0-9.]*' | awk '{print $NF}' | head -1 || true)

    [[ -z "$area" ]] && area="N/A"
    [[ -z "$cells" ]] && cells="N/A"
    [[ -z "$delay" ]] && delay="N/A"

    printf "%-30s  %6s  %10s  %10s  %s\n" "$name" "$cells" "$area" "$delay" "OK" | tee -a "$summary"
  else
    rc=$?
    st="FAIL"
    [[ $rc -eq 124 ]] && st="TIMEOUT"
    printf "%-30s  %6s  %10s  %10s  %s\n" "$name" "-" "-" "-" "$st" | tee -a "$summary"
  fi
}

run_one behavioral_multiply behavioral_multiply "chparam -set D ${D} -set R ${R} behavioral_multiply;"
run_one array_multiplier array_multiplier "chparam -set D ${D} -set R ${R} array_multiplier;"
run_one shift_add_multiplier shift_add_multiplier "chparam -set D ${D} -set R ${R} shift_add_multiplier;"
run_one booth_multiplier booth_multiplier "chparam -set D ${D} -set R ${R} booth_multiplier;"
run_one wallace_multiplier wallace_multiplier "chparam -set D ${D} -set R ${R} wallace_multiplier;"
run_one dadda_multiplier dadda_multiplier "chparam -set D ${D} -set R ${R} dadda_multiplier;"
run_one karatsuba_multiplier karatsuba_multiplier "chparam -set D ${D} -set R ${R} karatsuba_multiplier;"
run_one multiply_behavioral multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"behavioral\"\" multiply;"
run_one multiply_array multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"array\"\" multiply;"
run_one multiply_shift_add multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"shift_add\"\" multiply;"
run_one multiply_booth multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"booth\"\" multiply;"
run_one multiply_wallace multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"wallace\"\" multiply;"
run_one multiply_dadda multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"dadda\"\" multiply;"
run_one multiply_karatsuba multiply "chparam -set D ${D} -set R ${R} -set TOP \"\"karatsuba\"\" multiply;"

echo ""
echo "Summary:"
cat "$summary"
