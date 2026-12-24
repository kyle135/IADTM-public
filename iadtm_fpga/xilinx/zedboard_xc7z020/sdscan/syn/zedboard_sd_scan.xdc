# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# zedboard_sd_scan_top (BUG-101): the PmodSD in JA, the 100 MHz clock, LEDs, BTNC.
#----------------------------------------------------------------------------------------
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## BTNC (bank 34, VADJ), through two flops
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]
set_false_path -from [get_ports { i_btn_c }]

## Digilent PmodSD in JA (bank 13, 3.3 V), as ../s32x/syn/s32x_zedboard.xdc. Every SD flop
## is in its IOB, so the sampling point measured is the same in every build: what the
## scan steps through is the pin, not the routing.
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_sd_cs }]   ; # JA1 CS
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_sd_mosi }] ; # JA2 MOSI
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_sd_miso }] ; # JA3 MISO
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_sd_sclk }] ; # JA4 SCLK
set_property IOB TRUE [get_ports { o_sd_cs o_sd_mosi o_sd_sclk i_sd_miso }]
set_false_path -from [get_ports { i_sd_miso }]
set_false_path -to   [get_ports { o_sd_cs o_sd_mosi o_sd_sclk }]

## The PS's GPIO: xsdb's select, half period and start, and what it reads back (static
## while it reads; the start goes through two flops)
set_false_path -from [get_cells -hierarchical -filter { REF_NAME == PS7 }]
set_false_path -to   [get_cells -hierarchical -filter { REF_NAME == PS7 }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]
set_false_path -to [get_ports { o_led[*] }]
