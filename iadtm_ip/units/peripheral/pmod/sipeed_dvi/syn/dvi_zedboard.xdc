# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/dvi_zedboard.sv: Sipeed
# PMOD DVI on JD; status on the LEDs. Pin sites from the ZedBoard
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

## JA (PmodSD) is not used by this design.

## Sipeed PMOD DVI on JD (bank 13), plugged straight in. JD1-JD4 are JD1_P, JD1_N,
## JD2_P, JD2_N and JD7-JD10 are JD3_P, JD3_N, JD4_P, JD4_N. Each line is an LVCMOS33
## output; the design picks which TMDS wire goes on which line (SW7-SW5).
set_property -dict { PACKAGE_PIN V7   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[0] }] ; # JD1
set_property -dict { PACKAGE_PIN W7   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[1] }] ; # JD2
set_property -dict { PACKAGE_PIN V5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[2] }] ; # JD3
set_property -dict { PACKAGE_PIN V4   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[3] }] ; # JD4
set_property -dict { PACKAGE_PIN W6   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[4] }] ; # JD7
set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[5] }] ; # JD8
set_property -dict { PACKAGE_PIN U6   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[6] }] ; # JD9
set_property -dict { PACKAGE_PIN U5   IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_jd[7] }] ; # JD10

## Board I/O is slow or static: no I/O timing.
set_false_path -from [get_ports { i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] o_jd[*] }]
