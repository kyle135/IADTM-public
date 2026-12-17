# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for the PL board shell
# (hdl/fpga_top.sv). Pin sites and bank voltages are from the board's master XDC,
# zedboard_master_XDC_RevC_D_v3 (Avnet), as published in
#   https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc
# Digilent's forum notes that Avnet, not Digilent, maintains that file and that the
# master XDC was not changed for board revision F.
#
# Banks 13 and 33 are fixed at 3.3 V. Banks 34 (buttons) and 35 (switches) run from
# VADJ, which jumper J18 selects (1.8, 2.5 or 3.3 V). The master XDC defaults these
# banks to LVCMOS18; the same is used here. If J18 is set to 2.5 V or 3.3 V, change
# the two "VADJ" IOSTANDARD lines below to LVCMOS25 or LVCMOS33 to match.
#
# Zynq configures the PL through the PS, so the CFGBVS / CONFIG_VOLTAGE properties
# that 7-series XDCs usually set do not apply to this part.

## Clock: 100 MHz GCLK oscillator (bank 13, IO_L12P_T1_MRCC_13)
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]
# The MMCM's 25 MHz output clock is derived by Vivado from gclk.

## User LEDs LD0-LD7 (bank 33, 3.3 V)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }] ; # LD0
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }] ; # LD1
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }] ; # LD2
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }] ; # LD3
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }] ; # LD4
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }] ; # LD5
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }] ; # LD6
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }] ; # LD7

## Push-buttons (bank 34, VADJ). BTNC is the design reset.
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]  ; # BTNC  VADJ
set_property -dict { PACKAGE_PIN R18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[0] }] ; # BTNR  VADJ
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS18 } [get_ports { i_btn[1] }] ; # BTNL  VADJ
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports { i_btn[2] }] ; # BTND  VADJ
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[3] }] ; # BTNU  VADJ

## Slide switches SW0-SW7 (bank 35, VADJ). SW7 is M15 (corrected in the master XDC).
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }] ; # SW0  VADJ
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }] ; # SW1  VADJ
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }] ; # SW2  VADJ
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }] ; # SW3  VADJ
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }] ; # SW4  VADJ
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }] ; # SW5  VADJ
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }] ; # SW6  VADJ
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }] ; # SW7  VADJ

## VGA, 4 bits a channel (bank 33, 3.3 V). Bit 0 is the master XDC's "1" net
## (VGA-R1, -G1, -B1); bit 3 is "4". The grey-ramp pattern shows a reversed order.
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

## Timing exceptions
# Switches and buttons are asynchronous and go through debounce (two-stage
# synchroniser first); BTNC only drives the reset synchroniser's asynchronous clear.
set_false_path -from [get_ports { i_btn_c i_btn[*] i_sw[*] }]
# LEDs and the VGA resistor ladder have no external timing requirement. The VGA
# outputs come straight from IOB flip-flops so their edges stay aligned.
set_false_path -to [get_ports { o_led[*] o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]
set_property IOB TRUE [get_ports { o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]
