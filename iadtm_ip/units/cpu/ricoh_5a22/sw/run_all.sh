#!/bin/bash
# Author: Kyle D. Gilsdorf
# Run every ricoh_5a22 self-checking bench, then the instruction regression.
set -euo pipefail
SW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
status=0
for tb in ricoh_5a22_register_file_tb ricoh_5a22_decoder_tb ricoh_5a22_alu_tb; do
    bash "$SW_DIR/build_tb.sh" "$tb" "/tmp/ricoh_5a22_$tb" > /dev/null
    out="$("/tmp/ricoh_5a22_$tb/obj_dir/sim")"
    echo "$out" | grep -E '\[(PASS|FAIL)\]'
    echo "$out" | grep -q '\[PASS\]' || status=1
done
python3 "$SW_DIR/run_regression.py" | tail -3 || status=1
exit $status
