#!/bin/bash
# Author: Kyle D. Gilsdorf
# Load the scan image over JTAG, run the scan and print the pin groups.
# Usage: ./run.sh ["USB-Blaster [3-2.2]"]   (default: first cable Quartus finds)
# The image is volatile; power-cycling the board restores its flash image.
set -euo pipefail
cd "$(dirname "$0")"
HW="${1:-}"
[ -f output_files/omdazz_rzrd_pin_scan.sof ] || \
    quartus_sh --flow compile omdazz_rzrd_pin_scan > compile.log
CABLE=()
[ -n "$HW" ] && CABLE=(-c "$HW")
quartus_pgm "${CABLE[@]}" -m jtag -o "p;output_files/omdazz_rzrd_pin_scan.sof"
quartus_stp -t scan.tcl ${HW:+"$HW"} > scan.out
python3 -I analyze.py scan.out
