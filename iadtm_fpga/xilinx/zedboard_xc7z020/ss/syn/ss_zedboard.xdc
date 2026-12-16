# SPDX-License-Identifier: CERN-OHL-P-2.0
# ZedBoard (xc7z020clg484-1) constraints for hdl/ss_zedboard_top.sv, the Saturn (Saturn
# Gate 3 step 4). Pin sites as the repository's other ZedBoard constraints. The PS7's DDR
# and MIO pins are the PS's own; ps7_init sets them up.

## Clock: 100 MHz GCLK. Vivado derives the MMCM's 57.23 MHz from it.
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## BTNC: the console's reset button (bank 34, VADJ 1.8 V)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btnc }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## The button and the LEDs are slow and asynchronous: not timed.
set_false_path -from [get_ports { i_btnc }]
set_false_path -to   [get_ports { o_led[*] }]

## D7 (SS_GATES.md): every register and memory inside a hit_sh2 moves only on i_ce_sys,
## which never comes on two clocks in a row (hdl/ss_zed_core.sv), so a path that starts
## and ends inside the same SH-2 has two clocks. Paths into an SH-2 from ss_cbus, the
## devices and the clock enables keep one clock: those registers may change on any clock.
## (XDC has no foreach, so one block per CPU.)
set m_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_master/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $m_cells -to $m_cells
set_multicycle_path 1 -hold  -from $m_cells -to $m_cells
set s_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_slave/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $s_cells -to $s_cells
set_multicycle_path 1 -hold  -from $s_cells -to $s_cells
