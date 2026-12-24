# Author: Kyle D. Gilsdorf
# QMTECH XC7K325T development board: constraints both images share (hdl/fpga_top.sv and
# hdl/ddr3_test_top.sv): clock, LEDs, buttons and configuration. Pins as in
# qmtech_xc7k325t_master.xdc, which also has the Pmods, JP5 and where they come from.

## Clock: 50 MHz oscillator Y1 (bank 14, IO_L12P_T1_MRCC_14)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS33 } [get_ports { i_clk_50 }]
create_clock -period 20.000 -name clk_50 [get_ports { i_clk_50 }]
# The MMCM's 25 MHz and 200 MHz clocks are derived by Vivado from clk_50.

## LEDs, lit by 0 (bank 13, 3.3 V)
set_property -dict { PACKAGE_PIN R26  IOSTANDARD LVCMOS33 } [get_ports { o_led_d2_n }] ; # D2
set_property -dict { PACKAGE_PIN P26  IOSTANDARD LVCMOS33 } [get_ports { o_led_d3_n }] ; # D3
set_property -dict { PACKAGE_PIN N26  IOSTANDARD LVCMOS33 } [get_ports { o_led_d7_n }] ; # D7

## Buttons, 0 while pressed (bank 12, VCCO_12). The schematic feeds VCCO_12 from 3.3 V through
## R31 and R32; the manual's button drawing says 1.8 V. Measure JP5 pin 3 against pin 1 before
## the first load: if it is 1.8 V, change these two to LVCMOS18.
set_property -dict { PACKAGE_PIN V26  IOSTANDARD LVCMOS33 } [get_ports { i_sw2_n }]    ; # SW2
set_property -dict { PACKAGE_PIN U26  IOSTANDARD LVCMOS33 } [get_ports { i_sw3_n }]    ; # SW3

## Timing exceptions: the buttons go through debounce (a two-stage synchroniser first), and
## the LEDs have no timing requirement.
set_false_path -from [get_ports { i_sw2_n i_sw3_n }]
set_false_path -to   [get_ports { o_led_d2_n o_led_d3_n o_led_d7_n }]

## Configuration: bank 0 at 3.3 V with CFGBVS on 3.3 V, and the mode pins on master SPI, for
## the S25FL128L on four data lines. JTAG loads work in any mode.
set_property CFGBVS VCCO                      [current_design]
set_property CONFIG_VOLTAGE 3.3               [current_design]
set_property CONFIG_MODE SPIx4                [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4  [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE  [current_design]
