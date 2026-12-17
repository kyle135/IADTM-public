# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/nes_zedboard_top.sv: the NES
# with the picture on the VGA port, the APU through the ADAU1761, and the buttons and
# switches as the pad. Pins as in ../tg16/syn/tg16_zedboard.xdc (checked on the board).

## Clock: 100 MHz GCLK
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## The NES clocks below the MMCM's 50 MHz (Vivado derives that one).
## The core's 25 MHz system clock and the top's copy of it (r_pix_div, in phase by the
## reset release): both a divide-by-2 of the 50 MHz clock.
create_generated_clock -name nes_sys -source [get_pins u_nes/r_sys_clk_div_reg/C] -divide_by 2 \
    [get_pins u_nes/r_sys_clk_div_reg/Q]
create_generated_clock -name nes_pix -source [get_pins r_pix_div_reg/C] -divide_by 2 \
    [get_pins r_pix_div_reg/Q]
## The CPU clock: a register on the system clock's falling edge, high for one PPU dot
## (4 or 5 system clocks) every three dots (13 or 14 system clocks). Modelled at its
## shortest: high 4, period 13 system clocks (edges 2, 10 and 28 of the system clock's
## edges; falling-edge register, so one edge after the rising-edge 1, 9 and 27).
## The source is the divider's output, not u_nes/r_cpu_clk_reg/C: that pin is inverted, so
## Vivado counts its edges from the falling one and gives the clock no source latency.
create_generated_clock -name nes_cpu -source [get_pins u_nes/r_sys_clk_div_reg/Q] -edges {2 10 28} \
    [get_pins u_nes/r_cpu_clk_reg/Q]

## The card's settings (hdl/nes_zedboard_top.sv: r_mapper, r_mirror_v, r_chr_ram, r_chr_mask,
## r_prg_mask) latch once, when the card's game is in, and the console is held in reset
## until they have: no path from them is timed.
set_false_path -from [get_cells { r_mapper_reg[*] r_mirror_v_reg r_chr_ram_reg r_chr_mask_reg[*] r_prg_mask_reg[*] }]

## The mappers' bank and mirroring registers (CPU clock) to the CHR and nametable RAMs'
## address pins (system clock). They only steer the PPU's fetches. A CPU write to a mapper
## is never the cycle of a CHR or nametable write (the renderer's write strobes come from
## other CPU cycles), so a fetch in the first system clock after the write may see the
## old bank or the new one, as on the console, and nothing is written with it. Two system
## clocks for setup; the hold check stays on the edge before.
set_multicycle_path -setup -end 2 -from [get_cells -hierarchical -filter { NAME =~ u_nes/u_nes_cpu_map/u_nes_cart/* && IS_SEQUENTIAL }] \
    -to [get_pins -hierarchical -filter { NAME =~ u_nes/u_nes_vga_bg_test/r_chr_*/ADDR* || NAME =~ u_nes/u_nes_vga_bg_test/r_nametable_*/RADR* || NAME =~ u_nes/u_nes_vga_bg_test/r_nametable_*/WADR* }]
set_multicycle_path -hold  -end 1 -from [get_cells -hierarchical -filter { NAME =~ u_nes/u_nes_cpu_map/u_nes_cart/* && IS_SEQUENTIAL }] \
    -to [get_pins -hierarchical -filter { NAME =~ u_nes/u_nes_vga_bg_test/r_chr_*/ADDR* || NAME =~ u_nes/u_nes_vga_bg_test/r_nametable_*/RADR* || NAME =~ u_nes/u_nes_vga_bg_test/r_nametable_*/WADR* }]

## Digilent PmodSD in JA (bank 13, 3.3 V): as ../snes/syn/snes_zedboard.xdc (checked on the board)
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_sd_cs }]   ; # JA1 CS
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_sd_mosi }] ; # JA2 MOSI
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_sd_miso }] ; # JA3 MISO
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_sd_sclk }] ; # JA4 SCLK
## SPI at 6.25 MHz, MISO through two flops: no I/O timing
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
