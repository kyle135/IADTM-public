# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for sd_zedboard (from
# sipeed_sd_reader) with a Digilent PmodSD on JC and a Sipeed PMOD-DTx2 on JA as the
# display. Pin sites from the ZedBoard master XDC (zedboard_master_XDC_RevC_D_v3,
# https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc). JA and JC
# are in bank 13, fixed at 3.3 V; buttons (bank 34) and switches (bank 35) run from
# VADJ, 1.8 V with jumper J18 in its default position.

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

## Buttons (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]  ; # BTNC reset
set_property -dict { PACKAGE_PIN R18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[0] }] ; # BTNR
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS18 } [get_ports { i_btn[1] }] ; # BTNL
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports { i_btn[2] }] ; # BTND
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[3] }] ; # BTNU

## Switches (bank 35, VADJ)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }]

## Sipeed PMOD-DTx2 on JA (bank 13). Mapped on the board one pin at a time
## (2026-12-04, raw mode of dtx2_zedboard): with the module plugged straight in,
## JA1-JA4 carry C B E F and JA7-JA10 carry G A D SEL. SEL high lights the left digit
## (dtx2_mux SEL_LEFT = 1). This is not the order the module's silkscreen suggests.
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[2] }] ; # JA1  C
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[1] }] ; # JA2  B
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[4] }] ; # JA3  E
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[5] }] ; # JA4  F
set_property -dict { PACKAGE_PIN AB11 IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[6] }] ; # JA7  G
set_property -dict { PACKAGE_PIN AB10 IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[0] }] ; # JA8  A
set_property -dict { PACKAGE_PIN AB9  IOSTANDARD LVCMOS33 } [get_ports { o_dt_seg[3] }] ; # JA9  D
set_property -dict { PACKAGE_PIN AA8  IOSTANDARD LVCMOS33 } [get_ports { o_dt_sel }]    ; # JA10 SEL

## Digilent PmodSD on JC (bank 13), all eight signal lines pulled up. The design finds
## which line is which; on the board (2026-12-04) it found Digilent's documented order:
## JC1 CS, JC2 MOSI, JC3 MISO, JC4 SCLK, JC7 DAT1, JC8 DAT2, JC9 CD, JC10 WP.
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[0] }] ; # JC1
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[1] }] ; # JC2
set_property -dict { PACKAGE_PIN Y4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[2] }] ; # JC3
set_property -dict { PACKAGE_PIN AA4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[3] }] ; # JC4
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[4] }] ; # JC7
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[5] }] ; # JC8
set_property -dict { PACKAGE_PIN T4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[6] }] ; # JC9
set_property -dict { PACKAGE_PIN U4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_jc[7] }] ; # JC10

## Board I/O is slow (SPI at 250 kHz) and asynchronous: no I/O timing.
set_false_path -from [get_ports { i_btn_c i_btn[*] i_sw[*] io_jc[*] }]
set_false_path -to   [get_ports { o_led[*] o_dt_seg[*] o_dt_sel io_jc[*] }]
