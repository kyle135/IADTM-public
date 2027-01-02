# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# Greek on the ZedBoard (hdl/greek_zedboard_top.sv). Pins as in ../../zedboard.xdc.
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }] ; # LD0
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }] ; # LD1
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }] ; # LD2
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }] ; # LD3
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }] ; # LD4
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }] ; # LD5
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }] ; # LD6
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }] ; # LD7
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]  ; # BTNC  VADJ
set_property -dict { PACKAGE_PIN R18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[0] }] ; # BTNR  VADJ
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS18 } [get_ports { i_btn[1] }] ; # BTNL  VADJ
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports { i_btn[2] }] ; # BTND  VADJ
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports { i_btn[3] }] ; # BTNU  VADJ
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }]  ; # SW4   VADJ
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }]  ; # SW5   VADJ
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }]  ; # SW6   VADJ
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }]  ; # SW7   VADJ
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dp }] ; # JC2, iCESugar PMOD-USBHOST
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dn }] ; # JC8
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dp }] ; # JC1
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dn }] ; # JC7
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
set_property -dict { PACKAGE_PIN AB1  IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr0 }]  ; # AC-ADR0
set_property -dict { PACKAGE_PIN Y5   IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr1 }]  ; # AC-ADR1
set_property -dict { PACKAGE_PIN Y8   IOSTANDARD LVCMOS33 } [get_ports { o_ac_sdata }] ; # AC-GPIO0, DAC data
set_property -dict { PACKAGE_PIN AA6  IOSTANDARD LVCMOS33 } [get_ports { o_ac_bclk }]  ; # AC-GPIO2
set_property -dict { PACKAGE_PIN Y6   IOSTANDARD LVCMOS33 } [get_ports { o_ac_lrclk }] ; # AC-GPIO3
set_property -dict { PACKAGE_PIN AB2  IOSTANDARD LVCMOS33 } [get_ports { o_ac_mclk }]  ; # AC-MCLK
set_property -dict { PACKAGE_PIN AB4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_scl }] ; # AC-SCK
set_property -dict { PACKAGE_PIN AB5  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_sda }] ; # AC-SDA

create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## The codec's clock is a quarter of the board's, from a register. A pair of samples is still for 2048 clocks
## when the codec's side takes it, so nothing between the two is timed
create_generated_clock -name codec -source [get_ports { i_clk_100 }] -divide_by 4 [get_pins r_div_reg[1]/Q]
set_clock_groups -asynchronous -group [get_clocks gclk] -group [get_clocks codec]
set_false_path -to   [get_ports { o_ac_adr0 o_ac_adr1 o_ac_sdata o_ac_bclk o_ac_lrclk o_ac_mclk io_ac_scl io_ac_sda }]
set_false_path -from [get_ports { io_ac_scl io_ac_sda }]

## USB is oversampled, and the pads' buttons come over from its 48 MHz through two flops a bit (zedboard_usb_pad)
set_false_path -from [get_ports { io_usb* }]
set_false_path -to   [get_ports { io_usb* }]
set_false_path -to   [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_meta_reg* }]
# The sticks' bytes, taken at least two clocks after they have changed: so they have to be there within one
set_max_delay -datapath_only 10.0 -from [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/*r_sticks_reg* }] -to [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_at_reg* }]

## The buttons and switches are synchronised; the LEDs and the VGA ladder have no external timing requirement
set_false_path -from [get_ports { i_btn_c i_btn[*] i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]
set_property IOB TRUE [get_ports { o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]

## The SH-2's registers move only with r_ce, every second clock. The registers around it (greek_bus's
## below and greek's r_irl and r_sh2_rst_n) change only then too, but for the reset, which begins on any
## clock and lasts for many. So paths inside the SH-2, from it to to_bus and from from_bus to it have two
## clocks. Every other path has one.
set sh2      [get_cells -hier -filter { IS_SEQUENTIAL && NAME =~ u_greek/u_sh2/* }]
set to_bus   [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_greek/u_bus/r_on_reg* || NAME =~ u_greek/u_bus/r_free_reg* || NAME =~ u_greek/u_bus/r_post_reg* || NAME =~ u_greek/u_bus/r_line_reg* || NAME =~ u_greek/u_bus/r_left_reg* || NAME =~ u_greek/u_bus/o_adr_reg* || NAME =~ u_greek/u_bus/o_ram_adr_reg* || NAME =~ u_greek/u_bus/o_ram_wdat_reg* || NAME =~ u_greek/u_bus/*r_region_reg* || NAME =~ u_greek/u_bus/o_we_reg* || NAME =~ u_greek/u_bus/o_be_reg* || NAME =~ u_greek/u_bus/o_wdat_reg*) }]
set from_bus [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_greek/u_bus/r_ready_reg* || NAME =~ u_greek/u_bus/r_free_reg* || NAME =~ u_greek/u_bus/o_rdat_reg* || NAME =~ u_greek/u_bus/o_rdat_mate_reg* || NAME =~ u_greek/r_irl_reg* || NAME =~ u_greek/r_sh2_rst_n_reg*) }]
set_multicycle_path 2 -setup -from $sh2 -to $sh2
set_multicycle_path 1 -hold  -from $sh2 -to $sh2
set_multicycle_path 2 -setup -from $sh2 -to $to_bus
set_multicycle_path 1 -hold  -from $sh2 -to $to_bus
set_multicycle_path 2 -setup -from $from_bus -to $sh2
set_multicycle_path 1 -hold  -from $from_bus -to $sh2
