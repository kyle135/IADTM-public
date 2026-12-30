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

create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## The button is synchronised; the LEDs and the VGA ladder have no external timing requirement
set_false_path -from [get_ports { i_btn_c }]
set_false_path -to   [get_ports { o_led[*] o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]
set_property IOB TRUE [get_ports { o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]

## The SH-2's registers move only with r_ce, every third clock. The registers around it (greek_bus's
## r_on, o_adr, o_we, o_be, o_wdat, o_ready, o_rdat and greek's r_irl, r_sh2_rst_n) change only then
## too, but for the reset, which begins on any clock and lasts for many. So paths inside the SH-2, from
## it to the first five and from the rest to it have three clocks. Every other path has one.
set sh2      [get_cells -hier -filter { IS_SEQUENTIAL && NAME =~ u_greek/u_sh2/* }]
set to_bus   [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_greek/u_bus/r_on_reg* || NAME =~ u_greek/u_bus/o_adr_reg* || NAME =~ u_greek/u_bus/o_we_reg* || NAME =~ u_greek/u_bus/o_be_reg* || NAME =~ u_greek/u_bus/o_wdat_reg*) }]
set from_bus [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_greek/u_bus/o_ready_reg* || NAME =~ u_greek/u_bus/o_rdat_reg* || NAME =~ u_greek/r_irl_reg* || NAME =~ u_greek/r_sh2_rst_n_reg*) }]
set_multicycle_path 3 -setup -from $sh2 -to $sh2
set_multicycle_path 2 -hold  -from $sh2 -to $sh2
set_multicycle_path 3 -setup -from $sh2 -to $to_bus
set_multicycle_path 2 -hold  -from $sh2 -to $to_bus
set_multicycle_path 3 -setup -from $from_bus -to $sh2
set_multicycle_path 2 -hold  -from $from_bus -to $sh2
