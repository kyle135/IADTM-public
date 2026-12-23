# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/hdmi_pmod_zedboard.sv: the
# MuseLab/iCESugar PMOD-HDMI on JD; status on the LEDs. Pin sites from the ZedBoard
# master XDC (https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc).
# JD is in bank 13, fixed at 3.3 V; switches (bank 35) run from VADJ, 1.8 V
# with jumper J18 in its default position.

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

## iCESugar PMOD-HDMI on JD (bank 13), plugged straight in. Order from the v1.1 schematic
## (pmod-hdmi-v1.1.pdf, wuxx/icesugar), whose J1 has pin 12 across from pin 1: J1.1-J1.4 =
## D2-, D1-, D0-, CK- on JD1-JD4; J1.12-J1.9 = D2+, D1+, D0+, CK+ on JD7-JD10. NOT yet
## confirmed on the board, and no v1.0 schematic is published. iCESugar_usbhost found its
## rows exchanged; if this module's are too, SW7 up puts it right (then swap P and N here).
set_property -dict { PACKAGE_PIN V7   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[2] }] ; # JD1  D2- (red)
set_property -dict { PACKAGE_PIN W7   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[1] }] ; # JD2  D1- (green)
set_property -dict { PACKAGE_PIN V5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[0] }] ; # JD3  D0- (blue)
set_property -dict { PACKAGE_PIN V4   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_clk_n  }] ; # JD4  CK-
set_property -dict { PACKAGE_PIN W6   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[2] }] ; # JD7  D2+ (red)
set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[1] }] ; # JD8  D1+ (green)
set_property -dict { PACKAGE_PIN U6   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[0] }] ; # JD9  D0+ (blue)
set_property -dict { PACKAGE_PIN U5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_clk_p  }] ; # JD10 CK+

## Board I/O is slow or static: no I/O timing.
set_false_path -from [get_ports { i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] o_tmds_* }]
