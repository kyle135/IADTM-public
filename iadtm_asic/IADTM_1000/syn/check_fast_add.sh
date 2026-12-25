#!/usr/bin/env bash
# check_fast_add.sh <yosys with slang> <iadtm_ip> <sky130_fd_sc_hd .lib>
# Proves alu_fast_add with FAST_ADD_SKY130 equal to the generic one at 32 and 33 bits (the
# divider's trial subtraction is 33). A copy with a planted fault must then fail the proof.
set -euo pipefail
yosys=$1; ip=$2; lib=$3
here=$(cd "$(dirname "$0")/.." && pwd); out=$here/syn/out; mkdir -p "$out"
test -f "$lib" || { echo "[FAST_ADD] no .lib: '$lib'" >&2; exit 1; }
src="$ip/units/math/fixed_point/add/hdl/kogge_stone_add.sv $ip/units/cpu/mips32_1/alu/hdl/alu_fast_add.sv"
# Newer Yosys has read_slang built in, older ones load it as a plugin
plugin=(); "$yosys" -q -p "help read_slang" 2>&1 | grep -q "No such command" && plugin=(-m slang)

prove() {   # width, source of the cell version
    "$yosys" "${plugin[@]}" -q -l "$out/fast_add_$1.log" -p "
        read_slang --std 1800-2017 --top alu_fast_add -G D=$1 -D SYNTHESIS $src
        hierarchy -top alu_fast_add; proc; flatten; rename alu_fast_add generic; opt_clean
        design -stash generic
        read_slang --std 1800-2017 --top alu_fast_add -G D=$1 -D SYNTHESIS -D FAST_ADD_SKY130 $src $here/syn/sky130_cell_stubs.sv $2
        delete =sky130_fd_sc_hd__*
        read_liberty -ignore_miss_func $lib
        hierarchy -check -top alu_fast_add; proc; flatten; rename alu_fast_add cells; opt_clean
        design -stash cells
        design -copy-from generic generic; design -copy-from cells cells
        equiv_make generic cells both; hierarchy -top both; opt_clean
        equiv_simple -undef; equiv_status -assert"
}
for width in 32 33; do
    prove $width "$here/hdl/sky130_prefix_add.sv" || { echo "[FAST_ADD] $width bits: NOT proven equal" >&2; exit 1; }
    echo "[FAST_ADD] $width bits: equal"
done
# The fault: each level takes its lower group from the next bit instead of K bits down
sed 's/\.A2(w_g\[l\]\[i-K\])/.A2(w_g[l][i-1])/' "$here/hdl/sky130_prefix_add.sv" > "$out/fast_add_fault.sv"
cmp -s "$here/hdl/sky130_prefix_add.sv" "$out/fast_add_fault.sv" && { echo "[FAST_ADD] no fault planted" >&2; exit 1; }
if prove 32 "$out/fast_add_fault.sv" >/dev/null 2>&1; then
    echo "[FAST_ADD] the planted fault was not found" >&2; exit 1
fi
echo "[FAST_ADD] planted fault: found"
