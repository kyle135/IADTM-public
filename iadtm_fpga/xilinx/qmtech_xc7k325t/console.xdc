# Author: Kyle D. Gilsdorf
# The consoles' modules on this board, for every console image besides qmtech_xc7k325t.xdc
# and ddr3_port.xdc (README, "Console wiring"), and the paths between their clocks.
# Sites from qmtech_xc7k325t_master.xdc ("make pin_check"). Nothing here has been on a board.

## Sipeed PMOD DVI in J11, plugged straight in. The module's order as on the ZedBoard's JD
## (iadtm_ip units/peripheral/pmod/sipeed_dvi, confirmed there): pins 1-4 D2-, D1-, D0-, CK-,
## pins 7-10 the P wires. Each wire is an LVCMOS33 output from its own ODDR.
set_property -dict { PACKAGE_PIN C16  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[2] }] ; # J11 pin 1  D2- (red)
set_property -dict { PACKAGE_PIN A17  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[1] }] ; # J11 pin 2  D1- (green)
set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_n[0] }] ; # J11 pin 3  D0- (blue)
set_property -dict { PACKAGE_PIN A20  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_clk_n }] ; # J11 pin 4  CK-
set_property -dict { PACKAGE_PIN B16  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[2] }] ; # J11 pin 7  D2+
set_property -dict { PACKAGE_PIN B17  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[1] }] ; # J11 pin 8  D1+
set_property -dict { PACKAGE_PIN A19  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_d_p[0] }] ; # J11 pin 9  D0+
set_property -dict { PACKAGE_PIN B20  IOSTANDARD LVCMOS33 SLEW FAST DRIVE 16 } [get_ports { o_tmds_clk_p }] ; # J11 pin 10  CK+

## iCESugar PMOD-USBHOST in J12. The pull-downs are the host's.
set_property -dict { PACKAGE_PIN D23  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dp }] ; # J12 pin 2  USB-1 (top) D+
set_property -dict { PACKAGE_PIN D24  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dn }] ; # J12 pin 8  USB-1 D-
set_property -dict { PACKAGE_PIN E21  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dp }] ; # J12 pin 1  USB-2 (bottom) D+
set_property -dict { PACKAGE_PIN E22  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dn }] ; # J12 pin 7  USB-2 D-

## Digilent PmodSD in J13 (SPI)
set_property -dict { PACKAGE_PIN A24  IOSTANDARD LVCMOS33 } [get_ports { o_sd_cs }] ; # J13 pin 1  CS
set_property -dict { PACKAGE_PIN B26  IOSTANDARD LVCMOS33 } [get_ports { o_sd_mosi }] ; # J13 pin 2  MOSI
set_property -dict { PACKAGE_PIN D26  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_sd_miso }] ; # J13 pin 3  MISO
set_property -dict { PACKAGE_PIN F25  IOSTANDARD LVCMOS33 } [get_ports { o_sd_sclk }] ; # J13 pin 4  SCLK

## I2S DAC module on JP5, bank 12: the row of odd pins, beside ground (1) and 3.3 V (3)
set_property -dict { PACKAGE_PIN AD21 IOSTANDARD LVCMOS33 } [get_ports { o_i2s_sck }] ; # JP5 pin 5  SCK, held low
set_property -dict { PACKAGE_PIN AE22 IOSTANDARD LVCMOS33 } [get_ports { o_i2s_bck }] ; # JP5 pin 7  BCK
set_property -dict { PACKAGE_PIN AE23 IOSTANDARD LVCMOS33 } [get_ports { o_i2s_din }] ; # JP5 pin 9  DIN
set_property -dict { PACKAGE_PIN V21  IOSTANDARD LVCMOS33 } [get_ports { o_i2s_lck }] ; # JP5 pin 11  LCK

## USB is oversampled, SPI moves every second console clock or slower with MISO sampled a clock
## after the edge that launched it, and I2S's data changes on BCK's other edge.
set_false_path -from [get_ports { io_usb* i_sd_miso }]
set_false_path -to   [get_ports { io_usb* o_sd_* o_i2s_* }]

## Between clocks: single bits into two-flop synchronisers, the pads (zedboard_usb_pad)
## and DVI's reset. Each console's own are in its folder.
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_meta_reg* }]
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_dvi/r_rst5_n_reg* }]
