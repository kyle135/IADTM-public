#!/bin/bash
# time.sh <checkout> <prefix>
N=$1
L=/root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib
export NETLIST=$N TOP=asic_top CLK=i_clk RST=i_rst_n
M=$(ls /root/asic/sramlib/lib/*.lib | tr '\n' ' ')
STA=/root/asic/nix-openroad/bin/sta
S=/root/asic/bin/sta_sram2.tcl
cd /root/asic/t
for c in tt_025C_1v80 ss_100C_1v60; do
  LIBS="$L/sky130_fd_sc_hd__$c.lib $M" OUT=$2_$c $STA -no_splash -exit $S > $2_$c.log 2>&1 &
done
LIBS="$L/sky130_fd_sc_hd__tt_025C_1v80.lib $M" OUT=$2_tt $STA -no_splash -exit /root/asic/bin/sta_groups2.tcl > $2_groups.log 2>&1 &
wait
