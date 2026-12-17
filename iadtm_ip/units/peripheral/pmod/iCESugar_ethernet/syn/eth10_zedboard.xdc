# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/eth10_zedboard.sv: the
# iCESugar PMOD-Ethernet v1.0 (RJ45 jack with magnetics, no PHY) plugged straight into
# JB. Pin sites from iadtm_fpga/xilinx/zedboard_xc7z020/zedboard.xdc. JB is in bank 13,
# fixed at 3.3 V; the switches (bank 35) run from VADJ, 1.8 V with J18 in its default
# position.
#
# Module J1 -> JB (module plugged straight in): MDI3+ JB1, MDI2+ JB2, MDI1+ JB3,
# MDI0+ JB4, MDI3- JB7, MDI2- JB8, MDI1- JB9, MDI0- JB10. Only MDI0 (RJ45 1/2,
# transmit) and MDI1 (RJ45 3/6, receive) are used.

## Clock: 100 MHz GCLK
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## Switches (bank 35, VADJ)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }]

## Transmit pair MDI0: pseudo-differential LVCMOS33, slow slew to keep the harmonics down
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 12 } [get_ports { o_td_p }] ; # JB4  MDI0+
set_property -dict { PACKAGE_PIN V8   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 12 } [get_ports { o_td_n }] ; # JB10 MDI0-

## Receive pair MDI1: the pull-up and pull-down, joined through the transformer winding,
## hold the pair near mid-supply. 100 ohms across JB3 and JB9 terminates it (README).
## Found on the board (2026-12-05, a PC on auto MDI-X): the PC's signal arrives inverted
## on MDI1+/MDI1-, so RD+ is taken from JB9 (MDI1-) and RD- from JB3 (MDI1+).
set_property -dict { PACKAGE_PIN V9   IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports { i_rd_p }] ; # JB9 MDI1-
set_property -dict { PACKAGE_PIN V10  IOSTANDARD LVCMOS33 PULLUP   true } [get_ports { i_rd_n }] ; # JB3 MDI1+

## Board I/O is slow or asynchronous: no I/O timing (the receive pair is synchronised).
set_false_path -from [get_ports { i_sw[*] i_rd_p i_rd_n }]
set_false_path -to   [get_ports { o_led[*] o_td_p o_td_n }]
