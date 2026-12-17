# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for syn/ss_sh2_zedboard.sv, the
# hit_sh2 smoke test (FEAT-082, Gate 2). Pin sites as the repository's other ZedBoard
# constraints (Zedboard-Master.xdc): the LEDs are in bank 33 (3.3 V); the switches and
# BTNC run from VADJ, 1.8 V with jumper J18 in its default position.

## Clock: 100 MHz GCLK. Vivado derives the MMCM's 57.23 MHz from it.
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## BTNC: start again (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]

## Switches SW0-SW3 (bank 35, VADJ)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## The switches, the button and the LEDs are slow and asynchronous: not timed.
set_false_path -from [get_ports { i_btn_c i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] }]

## D7 (SS_SCOPE.md): inside u_sys (the SH-2, its memories and the test sequencer) every
## register and memory moves only on i_ce, which comes every other clock, so a path that
## starts and ends there has two clocks. The paths from the top's registers into u_sys
## (r_ce on the clock enables above all, which toggles every clock) keep one clock.
set sys_cells [get_cells -hier -filter { NAME =~ u_sys/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $sys_cells -to $sys_cells
set_multicycle_path 1 -hold  -from $sys_cells -to $sys_cells
