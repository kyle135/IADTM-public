#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
# Quartus 18.0 map+fit+sta of each SNES block alone on the Cyclone IV GX 150 (virtual pins,
# 20 ns clock). Usage: quartus_fit.sh [module...]; defaults to all blocks.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
QBIN="${QUARTUS_BIN:-/NAS/tools/altera/18.0lite/quartus/bin}"
DEVICE="${SNES_DEVICE:-EP4CGX150DF31I7}"
WORK="${SNES_QUARTUS_DIR:-/tmp/snes_quartus}"
MODS=("$@"); [ ${#MODS[@]} -gt 0 ] || MODS=(muldiv timing joypad clkdiv dma bbus ppu dsp apu cpu_io top)

for m in "${MODS[@]}"; do
  top="snes_$m"; [ "$m" = top ] && top=snes; d="$WORK/$m"
  rm -rf "$d"; mkdir -p "$d"
  cat > "$d/top.qsf" <<EOF
set_global_assignment -name FAMILY "Cyclone IV GX"
set_global_assignment -name DEVICE $DEVICE
set_global_assignment -name TOP_LEVEL_ENTITY $top
$(for f in "$HERE"/hdl/snes*.sv "$HERE"/../../cpu/ricoh_5a22/hdl/*.sv "$HERE"/../../cpu/sony_spc700/hdl/*.sv; do echo "set_global_assignment -name SYSTEMVERILOG_FILE $f"; done)
set_global_assignment -name SEARCH_PATH $HERE/../../cpu/ricoh_5a22/inc
set_global_assignment -name SDC_FILE top.sdc
set_instance_assignment -name VIRTUAL_PIN ON -to *
EOF
  echo 'create_clock -name i_clk -period 20.000 [get_ports i_clk]' > "$d/top.sdc"
  (cd "$d" && "$QBIN/quartus_map" top > map.log 2>&1 && "$QBIN/quartus_fit" top > fit.log 2>&1 \
     && "$QBIN/quartus_sta" top > sta.log 2>&1) || { echo "FAIL $top (see $d/*.log)"; exit 1; }
  f="$d/top.fit.summary"
  le=$(grep -m1 "^Total logic elements" "$f" | sed 's/.*: *//; s/ \/.*//')
  reg=$(grep -m1 "^Total registers" "$f" | sed 's/.*: *//')
  mem=$(grep -m1 "^Total memory bits" "$f" | sed 's/.*: *//; s/ \/.*//')
  mul=$(grep -m1 "^Embedded Multiplier" "$f" | sed 's/.*: *//; s/ \/.*//')
  fmax=$(grep -m1 -A4 "; Slow 1200mV 100C Model Fmax Summary" "$d/top.sta.rpt" | grep -m1 "; .* MHz" | awk -F';' '{gsub(/ /,"",$2); print $2}')
  [ -n "$fmax" ] || fmax=$(awk '/Slow 1200mV 100C Model Fmax Summary/{f=1} f&&/MHz/{gsub(/[; ]/," "); print $1" "$2; exit}' "$d/top.sta.rpt")
  echo "$top @ $DEVICE: LEs $le | regs $reg | mem bits $mem | 9b mults $mul | Fmax(slow 100C) $fmax"
done
