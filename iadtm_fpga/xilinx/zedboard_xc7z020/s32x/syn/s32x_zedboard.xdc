# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/s32x_zedboard_top.sv: the
# Sega 32X with its cartridge and SDRAM in the PS DDR, the picture on the VGA port, the sound
# through the ADAU1761, and the buttons, switches and USB controllers as the pads. The pins
# and the Mega Drive's exceptions are ../md/syn/md_zedboard.xdc's (checked on the board).

## Clock: 100 MHz GCLK. The MMCM's 53.69 MHz master clock and 26.85 MHz codec clock are
## derived by Vivado; they come from one MMCM, so the samples crossing between them are
## timed as related clocks.
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## The 68000 (mot_68000) changes state only on w_ce_68k, two enables every 7 master clocks
## and never fewer than 3 clocks apart, so paths from its registers to its registers get 3
## clocks (hold 2). The enable itself and the paths into the core from outside it stay
## single-cycle. See the mot_68000 README, "Clock Enable" (+28.96 ns out of context).
set_multicycle_path -setup 3 \
    -from [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_mot_68000/* && IS_SEQUENTIAL }] \
    -to   [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_mot_68000/* && IS_SEQUENTIAL }]
set_multicycle_path -hold 2 \
    -from [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_mot_68000/* && IS_SEQUENTIAL }] \
    -to   [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_mot_68000/* && IS_SEQUENTIAL }]

## The Z80 (zil_z80) changes state only on o_ce_z80, one enable every 15 master clocks
## (its README, i_ce), so paths from its registers to its registers get 2 clocks (hold 1).
set_multicycle_path -setup 2 \
    -from [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_z80/* && IS_SEQUENTIAL }] \
    -to   [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_z80/* && IS_SEQUENTIAL }]
set_multicycle_path -hold 1 \
    -from [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_z80/* && IS_SEQUENTIAL }] \
    -to   [get_cells -hierarchical -filter { NAME =~ u_core/u_s32x/u_md/u_z80/* && IS_SEQUENTIAL }]

## The SH-2s run on i_ce, 3 of every 7 master clocks and never two in a row (decision D4),
## so these paths have two clocks:
##   inside each SH-2;
##   into an SH-2, from the registers that change on i_ce only (reset, interrupt levels,
##     DREQ, s32x_bus's ready and data) and from r_owner, which changes while ready is low;
##   out of an SH-2 into the devices (s32x_sh2's word port, s32x_sdram, s32x_sys, s32x_cart,
##     s32x_vdp)
##     and s32x_bus's longwords: they take nothing before s32x_bus's r_dev, which is set a
##     clock after the SH-2's outputs change, and the SH-2 holds those while it is set.
## s32x_bus's own registers see a request in its first clock, so they get one clock.
set sh2 u_core/u_s32x/u_sh2
set in_cells [get_cells -hier -filter "IS_SEQUENTIAL && (NAME =~ $sh2/r_rst_n_reg* || NAME =~ $sh2/r_irl_reg* || NAME =~ $sh2/r_dreq_reg* || NAME =~ $sh2/u_bus/r_ready_reg* || NAME =~ $sh2/u_bus/o_m_rdat_reg* || NAME =~ $sh2/u_bus/r_owner_reg*)"]
set m_cells [get_cells -hier -filter "IS_SEQUENTIAL && NAME =~ $sh2/u_master/*"]
set s_cells [get_cells -hier -filter "IS_SEQUENTIAL && NAME =~ $sh2/u_slave/*"]
set d_cells [get_cells -hier -filter "IS_SEQUENTIAL && (NAME =~ u_core/u_s32x/u_sdram/* || NAME =~ u_core/u_s32x/u_sys/* || NAME =~ u_core/u_s32x/u_cart/* || NAME =~ u_core/u_s32x/u_vdp/* || (NAME =~ $sh2/* && NAME !~ $sh2/u_master/* && NAME !~ $sh2/u_slave/* && (NAME !~ $sh2/u_bus/* || NAME =~ $sh2/u_bus/r_buf_reg*)))"]
set_multicycle_path 2 -setup -from $m_cells  -to $m_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $m_cells
set_multicycle_path 2 -setup -from $s_cells  -to $s_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $s_cells
set_multicycle_path 2 -setup -from $in_cells -to $m_cells
set_multicycle_path 1 -hold  -from $in_cells -to $m_cells
set_multicycle_path 2 -setup -from $in_cells -to $s_cells
set_multicycle_path 1 -hold  -from $in_cells -to $s_cells
set_multicycle_path 2 -setup -from $m_cells  -to $d_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $d_cells
set_multicycle_path 2 -setup -from $s_cells  -to $d_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $d_cells

## The PS's FCLK_RESET0_N is synchronised (two flops) on the master clock
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_core/r_ps_s_reg[0]* }]
## The monitor's select comes from the PS's GPIO, through two flops
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_core/r_sel_s_reg[0]* }]

## Digilent PmodSD in JA (bank 13, 3.3 V): as ../snes/syn/snes_zedboard.xdc (checked on the board)
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_sd_cs }]   ; # JA1 CS
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_sd_mosi }] ; # JA2 MOSI
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_sd_miso }] ; # JA3 MISO
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_sd_sclk }] ; # JA4 SCLK
## SPI at 9 MHz or less, MISO through two flops: no I/O timing
set_false_path -from [get_ports { i_sd_miso }]
set_false_path -to   [get_ports { o_sd_cs o_sd_mosi o_sd_sclk }]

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

## Board I/O: buttons and switches are synchronised; LEDs and the VGA ladder have no
## external timing requirement.
set_false_path -from [get_ports { i_btn_c i_btn[*] i_sw[*] }]
set_false_path -to   [get_ports { o_led[*] o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]

## ADAU1761 audio codec (bank 13, 3.3 V), pins from the ZedBoard master XDC
## (Digilent digilent-xdc Zedboard-Master.xdc, "Audio Codec - Bank 13")
set_property -dict { PACKAGE_PIN AB1  IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr0 }]  ; # AC-ADR0
set_property -dict { PACKAGE_PIN Y5   IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr1 }]  ; # AC-ADR1
set_property -dict { PACKAGE_PIN Y8   IOSTANDARD LVCMOS33 } [get_ports { o_ac_sdata }] ; # AC-GPIO0, DAC data
set_property -dict { PACKAGE_PIN AA6  IOSTANDARD LVCMOS33 } [get_ports { o_ac_bclk }]  ; # AC-GPIO2
set_property -dict { PACKAGE_PIN Y6   IOSTANDARD LVCMOS33 } [get_ports { o_ac_lrclk }] ; # AC-GPIO3
set_property -dict { PACKAGE_PIN AB2  IOSTANDARD LVCMOS33 } [get_ports { o_ac_mclk }]  ; # AC-MCLK
set_property -dict { PACKAGE_PIN AB4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_scl }] ; # AC-SCK
set_property -dict { PACKAGE_PIN AB5  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_sda }] ; # AC-SDA

## The codec's pins: MCLK is the master clock forwarded by an ODDR; I2S and I2C move many
## master clocks apart, so none has an external timing requirement.
set_false_path -to   [get_ports { o_ac_adr0 o_ac_adr1 o_ac_sdata o_ac_bclk o_ac_lrclk o_ac_mclk io_ac_scl io_ac_sda }]
set_false_path -from [get_ports { io_ac_scl io_ac_sda }]

## iCESugar PMOD-USBHOST in JC (bank 13, 3.3 V): pins measured on the board 2026-12-09
## (iadtm_ip/units/peripheral/pmod/iCESugar_usbhost). The pads' pull-downs are the host's.
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dp }] ; # JC2
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dn }] ; # JC8
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dp }] ; # JC1
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dn }] ; # JC7

## USB is oversampled (a synchroniser on each pad), and the buttons cross from the 48 MHz
## USB clock to the master clock through two flops a bit (zedboard_usb_pad)
set_false_path -from [get_ports { io_usb* }]
set_false_path -to   [get_ports { io_usb* }]
set_false_path -to   [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_meta_reg* }]
