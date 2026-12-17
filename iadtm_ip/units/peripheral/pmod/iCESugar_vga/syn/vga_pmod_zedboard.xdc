# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/vga_pmod_zedboard.sv:
# MuseLab/iCESugar PMOD-VGA v1.1 with its J2 in JA and its J3 in JB; the same picture on
# the ZedBoard's VGA port. Pin sites from iadtm_fpga/xilinx/zedboard_xc7z020/zedboard.xdc
# and the ZedBoard master XDC
# (https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc). JA and JB
# are in bank 13, fixed at 3.3 V; the VGA port and LEDs are in bank 33 (3.3 V); the
# switches and buttons run from VADJ, 1.8 V with jumper J18 in its default position.

## Clock: 100 MHz GCLK
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]
# The MMCM's 25 MHz output clock is derived by Vivado from gclk.

## BTNC: reset (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]

## Switches (bank 35, VADJ)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## PMOD-VGA J2 in JA (bank 13). The module numbers its 2x6 header with pin 12 across
## from pin 1 (GND 5/8, 3V3 6/7), so its pins 12-9 land on the host's pins 7-10.
## From the schematic (pmod-vga-v1.1.pdf, wuxx/icesugar): J2.1-J2.4 = R0-R3, J2.12-J2.9 = B0-B3.
## Not yet checked on the board; the ramps pattern (SW1-SW0 = 10) shows a wrong order.
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_r[0] }] ; # JA1  R0
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_pmod_r[1] }] ; # JA2  R1
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_r[2] }] ; # JA3  R2
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_r[3] }] ; # JA4  R3
set_property -dict { PACKAGE_PIN AB11 IOSTANDARD LVCMOS33 } [get_ports { o_pmod_b[0] }] ; # JA7  B0
set_property -dict { PACKAGE_PIN AB10 IOSTANDARD LVCMOS33 } [get_ports { o_pmod_b[1] }] ; # JA8  B1
set_property -dict { PACKAGE_PIN AB9  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_b[2] }] ; # JA9  B2
set_property -dict { PACKAGE_PIN AA8  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_b[3] }] ; # JA10 B3

## PMOD-VGA J3 in JB (bank 13): J3.1-J3.4 = G0-G3, J3.12 = HS, J3.11 = VS; J3.10 and
## J3.9 (JB9, JB10) are not connected on the module.
set_property -dict { PACKAGE_PIN W12  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_g[0] }] ; # JB1  G0
set_property -dict { PACKAGE_PIN W11  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_g[1] }] ; # JB2  G1
set_property -dict { PACKAGE_PIN V10  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_g[2] }] ; # JB3  G2
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 } [get_ports { o_pmod_g[3] }] ; # JB4  G3
set_property -dict { PACKAGE_PIN V12  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_hs }]   ; # JB7  HS
set_property -dict { PACKAGE_PIN W10  IOSTANDARD LVCMOS33 } [get_ports { o_pmod_vs }]   ; # JB8  VS

## ZedBoard VGA, 4 bits a channel (bank 33). Bit 0 is the master XDC's "1" net.
set_property -dict { PACKAGE_PIN V20  IOSTANDARD LVCMOS33 } [get_ports { o_vga_r[0] }] ; # VGA-R1
set_property -dict { PACKAGE_PIN U20  IOSTANDARD LVCMOS33 } [get_ports { o_vga_r[1] }] ; # VGA-R2
set_property -dict { PACKAGE_PIN V19  IOSTANDARD LVCMOS33 } [get_ports { o_vga_r[2] }] ; # VGA-R3
set_property -dict { PACKAGE_PIN V18  IOSTANDARD LVCMOS33 } [get_ports { o_vga_r[3] }] ; # VGA-R4
set_property -dict { PACKAGE_PIN AB22 IOSTANDARD LVCMOS33 } [get_ports { o_vga_g[0] }] ; # VGA-G1
set_property -dict { PACKAGE_PIN AA22 IOSTANDARD LVCMOS33 } [get_ports { o_vga_g[1] }] ; # VGA-G2
set_property -dict { PACKAGE_PIN AB21 IOSTANDARD LVCMOS33 } [get_ports { o_vga_g[2] }] ; # VGA-G3
set_property -dict { PACKAGE_PIN AA21 IOSTANDARD LVCMOS33 } [get_ports { o_vga_g[3] }] ; # VGA-G4
set_property -dict { PACKAGE_PIN Y21  IOSTANDARD LVCMOS33 } [get_ports { o_vga_b[0] }] ; # VGA-B1
set_property -dict { PACKAGE_PIN Y20  IOSTANDARD LVCMOS33 } [get_ports { o_vga_b[1] }] ; # VGA-B2
set_property -dict { PACKAGE_PIN AB20 IOSTANDARD LVCMOS33 } [get_ports { o_vga_b[2] }] ; # VGA-B3
set_property -dict { PACKAGE_PIN AB19 IOSTANDARD LVCMOS33 } [get_ports { o_vga_b[3] }] ; # VGA-B4
set_property -dict { PACKAGE_PIN AA19 IOSTANDARD LVCMOS33 } [get_ports { o_vga_hs }]   ; # VGA-HS
set_property -dict { PACKAGE_PIN Y19  IOSTANDARD LVCMOS33 } [get_ports { o_vga_vs }]   ; # VGA-VS

## Board I/O: the switches and BTNC are synchronised; LEDs and both VGA outputs have no
## external timing requirement. The VGA outputs come straight from IOB flip-flops so
## their edges stay aligned.
set_false_path -from [get_ports { i_btn_c i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] o_pmod_* o_vga_* }]
set_property IOB TRUE [get_ports { o_pmod_* o_vga_* }]
