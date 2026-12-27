#!/bin/bash
# time.sh <checkout> <prefix>
N=$(ls $1/iadtm_asic/IADTM_1000/runs/asic_top_native/*yosys-synthesis/asic_top.nl.v)
L=/root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib
export NETLIST=$N TOP=asic_top CLK=i_clk RST=i_rst_n
M=$(ls /root/asic/sramlib/lib/*.lib | tr '\n' ' ')
STA=/root/asic/nix-openroad/bin/sta
S=/mnt/project-files/asic-synthesis/sram-macros/sta_sram.tcl
cd /root/asic/t
for c in tt_025C_1v80 ss_100C_1v60; do
  LIBS="$L/sky130_fd_sc_hd__$c.lib $M" OUT=$2_$c $STA -no_splash -exit $S > $2_$c.log 2>&1 &
done
LIBS="$L/sky130_fd_sc_hd__tt_025C_1v80.lib $M" OUT=$2_tt $STA -no_splash -exit /root/asic/bin/sta_groups.tcl > $2_groups.log 2>&1 &
wait
