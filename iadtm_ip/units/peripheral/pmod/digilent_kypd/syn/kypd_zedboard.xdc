# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/kypd_zedboard.sv:
# Digilent PmodKYPD plugged straight into JA. Pin sites from the ZedBoard master XDC
# (https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc). JA is in
# bank 13, fixed at 3.3 V; BTNC (bank 34) runs from VADJ, 1.8 V by default.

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

## BTNC (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]

## PmodKYPD on JA (bank 13), Digilent's pinout: pins 1-4 COL4..COL1, pins 7-10
## ROW4..ROW1. Columns are driven low one at a time and otherwise released; all eight
## lines have pull-ups.
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { o_kp_col[3] }] ; # JA1  COL4 (A B C D)
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { o_kp_col[2] }] ; # JA2  COL3 (3 6 9 E)
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { o_kp_col[1] }] ; # JA3  COL2 (2 5 8 F)
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { o_kp_col[0] }] ; # JA4  COL1 (1 4 7 0)
set_property -dict { PACKAGE_PIN AB11 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_kp_row[3] }] ; # JA7  ROW4 (0 F E D)
set_property -dict { PACKAGE_PIN AB10 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_kp_row[2] }] ; # JA8  ROW3 (7 8 9 C)
set_property -dict { PACKAGE_PIN AB9  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_kp_row[1] }] ; # JA9  ROW2 (4 5 6 B)
set_property -dict { PACKAGE_PIN AA8  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_kp_row[0] }] ; # JA10 ROW1 (1 2 3 A)

## Board I/O is slow: no I/O timing.
set_false_path -from [get_ports { i_btn_c i_kp_row[*] }]
set_false_path -to   [get_ports { o_led[*] o_kp_col[*] }]
