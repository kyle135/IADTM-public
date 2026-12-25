#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
# Quartus synthesis, fit and timing of the whole 4D/70 system on the QMTECH board's FPGA, with
# virtual pins, so it needs no board top level. Usage (from make quartus_fit, which sets
# HDL_FILES and HDL_INCLUDE): quartus_fit.sh. Reports go to $WORK and a summary to stdout.
set -euo pipefail
QBIN="${QUARTUS_BIN:-/NAS/tools/altera/18.0lite/quartus/bin}"
DEVICE="${SGI_DEVICE:-EP4CGX150DF27I7}"
WORK="${SGI_QUARTUS_DIR:-/tmp/sgi_iris_4d70_quartus}"
PERIOD="${SGI_PERIOD_NS:-40.000}"
SEED="${SGI_SEED:-1}"
TOP=sgi_iris_4d70

mkdir -p "$WORK"
{
  echo 'set_global_assignment -name FAMILY "Cyclone IV GX"'
  echo "set_global_assignment -name DEVICE $DEVICE"
  echo "set_global_assignment -name TOP_LEVEL_ENTITY $TOP"
  echo 'set_global_assignment -name MIN_CORE_JUNCTION_TEMP "-40"'
  echo 'set_global_assignment -name MAX_CORE_JUNCTION_TEMP 100'
  echo "set_global_assignment -name SEED $SEED"
  echo 'set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL'
  for d in $HDL_INCLUDE; do echo "set_global_assignment -name SEARCH_PATH $d"; done
  for f in $(printf "%s\n" $HDL_FILES | awk "!s[\$0]++"); do echo "set_global_assignment -name SYSTEMVERILOG_FILE $f"; done
  echo 'set_global_assignment -name SDC_FILE top.sdc'
  # Every port but the clock, by name: an OFF for i_clk does not override a wildcard's ON, and a
  # virtual clock pin leaves the design without a clock to time
  for p in $(sed -nE 's#//.*##; s/^ *(input|output) .* ([io]_[a-z0-9_]+) *,? *$/\2/p' "hdl/$TOP.sv"); do
    [ "$p" = i_clk ] && continue
    echo "set_instance_assignment -name VIRTUAL_PIN ON -to $p"
    echo "set_instance_assignment -name VIRTUAL_PIN ON -to $p[*]"
  done
} > "$WORK/top.qsf"
{
  echo "create_clock -name i_clk -period $PERIOD [get_ports i_clk]"
  echo 'derive_clock_uncertainty'
  # coprocessor_1 holds an FP arithmetic operation in EX, operands stable, for FPU_LATENCY = 25
  # clocks (as mips32_1/syn/pnr_vivado.tcl allows): its results are used only when fp_done. The
  # exception goes through the units' outputs, which coprocessor_1 keeps, not their insides:
  # synthesis shares logic between them and the compare units, which have one clock
  echo 'set fp [get_pins -compatibility_mode {'
  for n in fp_result fp_overflow fp_underflow fp_invalid fp_div_by_zero fp_inexact fp_sqrt_result fp_sqrt_invalid \
      fp_sqrt_inexact fp_cvt_ws_result fp_cvt_ws_invalid fp_cvt_ws_inexact fp_cvt_sw_result fp_cvt_sw_inexact \
      fp_result_d fp_overflow_d fp_underflow_d fp_invalid_d fp_div_by_zero_d fp_inexact_d fp_cvt_ds_result \
      fp_cvt_dw_result fp_cvt_ds_invalid fp_cvt_sd_result fp_cvt_wd_result fp_cvt_sd_invalid fp_cvt_sd_overflow \
      fp_cvt_sd_underflow fp_cvt_sd_inexact fp_cvt_wd_invalid fp_cvt_wd_inexact; do
    echo "  *|coprocessor_1:*|$n|combout *|coprocessor_1:*|$n[*]|combout"
  done
  echo '}]'
  echo 'if {[get_collection_size $fp] < 200} { error "FP arithmetic outputs not found: the multicycle constraint would be missing" }'
  echo 'set_multicycle_path -setup 25 -through $fp'
  echo 'set_multicycle_path -hold  24 -through $fp'
} > "$WORK/top.sdc"

cd "$WORK"
for t in map fit sta; do
  if ! "$QBIN/quartus_$t" top > "$t.log" 2>&1; then
    echo "FAIL: quartus_$t"
    grep -m20 '^ *Error' "$t.log" || tail -20 "$t.log"
    exit 1
  fi
done
grep -E '^(Total|Embedded|Device|Fitter Status)' top.fit.summary
grep -A6 'Model Fmax Summary  ' top.sta.rpt
grep -E '^Type|^Slack|^TNS' top.sta.summary
