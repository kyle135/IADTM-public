#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
# Program build/ml505.bit into both XCF32P Platform Flash PROMs (UG347 §23) so the FPGA
# configures itself at power-up, in time for a PCIe host's enumeration.
#
# CCB = internal clock, parallel, master, 40 (the factory 0xFFF0): the PROM drives CCLK
# and the FPGA loads in Slave SelectMAP, so SW3 positions 4-6 (MODE[2:0]) must be 110 and
# 1-3 (Config Address) 000. OpenOCD's xcf driver writes one revision covering the whole
# PROM and bit-reverses a plain .bin (sync word AA995566) for the parallel interface.
# Both PROMs get the same image, so it does not matter which one the FPGA reads first.
# This replaces whatever the PROMs held (the factory demos).
set -euo pipefail
cd "$(dirname "$0")/.."
ISE=/NAS/tools/xilinx/ISE/14.7/ISE_DS/ISE
OPENOCD=/NAS/tools/oss-cad-suite/bin/openocd
env -u LD_LIBRARY_PATH XILINX=$ISE $ISE/bin/lin64/promgen -w -p bin -u 0 build/ml505.bit -o build/ml505_prom.bin > build/promgen.log
# promgen's .bin is already in PROM (SelectMAP) bit order: sync word 55 99 AA 66. The xcf
# driver only recognizes that order when the sync word is at bytes 16-19, so it would
# reverse every byte again. Give it the plain bitstream order (AA 99 55 66) instead; it
# reverses it once, which stores promgen's order.
python3 -c "
import sys
r = bytes(int(f'{b:08b}'[::-1], 2) for b in range(256))
d = open('build/ml505_prom.bin', 'rb').read()
open('build/ml505_prom_plain.bin', 'wb').write(d.translate(r))
"
echo "image: $(stat -c %s build/ml505_prom_plain.bin) bytes"
$OPENOCD -f ml505_openocd.cfg -c "
  target create xcf0.t testee -chain-position xcf0.flash
  target create xcf1.t testee -chain-position xcf1.flash
  flash bank xcf0.b xcf 0 0 0 0 xcf0.t
  flash bank xcf1.b xcf 0 0 0 0 xcf1.t
  init
  foreach b {0 1} {
    flash probe \$b
    xcf ccb \$b internal parallel master 40
    flash erase_sector \$b 0 last
    flash write_bank \$b build/ml505_prom_plain.bin 0
    flash read_bank \$b build/prom\${b}_readback.bin 0 [file size build/ml505_prom_plain.bin]
    xcf ccb \$b
  }
  shutdown"
