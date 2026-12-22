#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
# Quartus synthesis, fit and timing of the whole 4D/70 system on the QMTECH board's FPGA, with
# virtual pins, so it needs no board top level. Usage (from make quartus_fit, which sets
# HDL_FILES and HDL_INCLUDE): quartus_fit.sh. Reports go to $WORK and a summary to stdout.
set -euo pipefail
QBIN="${QUARTUS_BIN:-/NAS/tools/altera/18.0/quartus/bin}"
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
  echo 'set_instance_assignment -name VIRTUAL_PIN ON -to *'
  echo 'set_instance_assignment -name VIRTUAL_PIN OFF -to i_clk'
} > "$WORK/top.qsf"
{
  echo "create_clock -name i_clk -period $PERIOD [get_ports i_clk]"
  echo 'derive_clock_uncertainty'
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
