#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Synthesize, place and route one iadtm_ip top for a Lattice iCE40 with sv2v, Yosys,
# nextpnr-ice40 and icetime, and report its timing.
#
# run_ice40_impl.sh <sv2v> <yosys> <nextpnr-ice40> <icetime> <top> <device> <package> \
#     <sources.f> <includes.f> <constraints.pcf> [define ...]
#
# <device> is the nextpnr / icetime device name (hx8k, up5k, ...). The PCF sets the
# clock targets (set_frequency <net> <MHz>) and any pins; nextpnr places the I/O the
# PCF leaves out. I/O timing is not constrained, so the reports cover the
# register-to-register paths. Output is written to the current directory:
#   <top>.v                            sv2v conversion of the sources
#   <top>_synth.log, <top>.json        Yosys synth_ice40 log (with stat) and netlist
#   <top>_pnr.log, <top>_report.json   nextpnr log and its utilization/timing report
#   <top>.asc                          placed and routed design
#   <top>_icetime.rpt                  icetime's timing analysis of the .asc
#   <top>_impl_summary.txt             utilization, Fmax per clock from nextpnr, and
#                                      icetime's worst path
#----------------------------------------------------------------------------------------
set -euo pipefail

if [ $# -lt 10 ]; then
    echo "usage: run_ice40_impl.sh <sv2v> <yosys> <nextpnr-ice40> <icetime> <top> <device> <package> <sources.f> <includes.f> <constraints.pcf> [define ...]" 1>&2
    exit 1
fi
sv2v=$1 yosys=$2 nextpnr=$3 icetime=$4 top=$5 device=$6 package=$7
source_list=$8 include_list=$9 pcf=${10}
shift 10

[ -f "$pcf" ] || { echo "missing constraints file: $pcf" 1>&2; exit 1; }

# sv2v converts the sources, as one unit, to Verilog-2005 for the Yosys front end
sv2v_args=(--top "$top" -w "$top.v")
for define in "$@"; do
    sv2v_args+=(-D "$define")
done
while read -r include; do
    if [ -n "$include" ] && [ -d "$include" ]; then
        sv2v_args+=(-I "$include")
    fi
done < "$include_list"
sources=0
while read -r source; do
    [ -n "$source" ] || continue
    [ -f "$source" ] || { echo "missing HDL source: $source" 1>&2; exit 1; }
    case "${source,,}" in
        *.vh|*.svh) continue ;;
    esac
    sv2v_args+=("$source")
    sources=$((sources + 1))
done < "$source_list"
[ "$sources" -gt 0 ] || { echo "HDL source list is empty: $source_list" 1>&2; exit 1; }

"$sv2v" "${sv2v_args[@]}"

cat > "${top}_synth.ys" <<EOF
read_verilog $top.v
synth_ice40 -top $top -json $top.json
EOF

"$yosys" -q -l "${top}_synth.log" -s "${top}_synth.ys"

# Timing-driven place and route. A missed target still writes the reports, as the
# vendor targets do; the summary shows the result. nextpnr warns once per I/O the PCF
# leaves out, so its messages go to the log only.
"$nextpnr" --"$device" --package "$package" --json "$top.json" \
    --pcf "$pcf" --pcf-allow-unconstrained --timing-allow-fail \
    --asc "$top.asc" --report "${top}_report.json" --log "${top}_pnr.log" -q \
    > /dev/null 2>&1 || { tail -n 20 "${top}_pnr.log" 1>&2; exit 1; }

# icetime's topological analysis of the routed design, register to register (-i)
"$icetime" -d "$device" -P "$package" -i -t -r "${top}_icetime.rpt" "$top.asc" > /dev/null

#----------------------------------------------------------------------------------------
# Summary: utilization and Fmax per clock from nextpnr, worst path from icetime
#----------------------------------------------------------------------------------------
python3 -I - "$top" "$device" "$package" "$(basename "$pcf")" > "${top}_impl_summary.txt" <<'EOF'
import json, re, sys
top, device, package, pcf = sys.argv[1:5]
print(f"top {top}  device {device}-{package}  constraints {pcf}")
with open(f"{top}_report.json") as handle:
    report = json.load(handle)
for bel, use in sorted(report.get("utilization", {}).items()):
    if use["used"]:
        print(f"{bel:<16} {use['used']:>6} / {use['available']}")
fmax = report.get("fmax", {})
if not fmax:
    print("no constrained clock: add set_frequency to the PCF")
for clock, timing in sorted(fmax.items()):
    achieved, target = timing["achieved"], timing["constraint"]
    verdict = "met" if achieved >= target else "VIOLATED"
    print(f"{clock}  target {target:.1f} MHz  Fmax {achieved:.1f} MHz  ({verdict})")
with open(f"{top}_icetime.rpt") as handle:
    paths = re.findall(r"Total path delay: .*", handle.read())
if paths:
    print(f"icetime  {paths[-1]}")
EOF

while read -r line; do
    echo "[ice40_impl] $line"
done < "${top}_impl_summary.txt"
