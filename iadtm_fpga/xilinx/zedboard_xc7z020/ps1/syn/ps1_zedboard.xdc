# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/ps1_zedboard_top.sv: the PS1
# with its memories in the PS DDR, the picture on the VGA port, sound through the ADAU1761.
# Pins as in the GPU-only demo (removed 2026-12-16; VGA, LEDs, BTNC checked on the board) and ../nes (the codec).
# The PS's DDR and MIO pins belong to the PS7 and are set up by ps7_init, not here.

## Clock: 100 MHz GCLK
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## The MMCM's clocks: VGA (CLKOUT0, 25.155 MHz), PS1 (CLKOUT1, 33.854 MHz), codec (CLKOUT2,
## 22.569 MHz). They meet only through synchronisers: the scan-out's display registers
## (PS1 to VGA); with VRAM in DDR (FEAT-091), ps1_vram_ddr's dual-clock line buffer, its
## span requests (VGA to PS1) and completions (PS1 to VGA) as fields held around a toggle
## that crosses through two flip-flops (they change at most once a VGA line, and a
## completion takes a whole burst), its reset, and the late-line flag and toggle (VGA to
## PS1, for LD5 and ps1_perf); the sample toggle and its held sample (PS1 to codec);
## VSYNC and the codec status for the LEDs. HP0 and HP1 run on the PS1 clock (the PS
## crosses to its DDR clock inside)
set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT0]] \
    -group [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT1]] \
    -group [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT2]]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## Button (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]  ; # BTNC reset
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw0 }]    ; # SW0: LEDs show ps1_ddr debug
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw1 }]    ; # SW1: LEDs show the SD card
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw5 }]    ; # SW5: volume mode
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw6 }]    ; # SW6: scanlines
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports { i_btn_u }]  ; # BTNU: louder
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_d }]  ; # BTND: quieter

## VGA, 4 bits a channel (bank 33, 3.3 V); bit 0 is the master XDC's "1" net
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

## ADAU1761 audio codec (bank 13, 3.3 V), pins from the ZedBoard master XDC
set_property -dict { PACKAGE_PIN AB1  IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr0 }]  ; # AC-ADR0
set_property -dict { PACKAGE_PIN Y5   IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr1 }]  ; # AC-ADR1
set_property -dict { PACKAGE_PIN Y8   IOSTANDARD LVCMOS33 } [get_ports { o_ac_sdata }] ; # AC-GPIO0, DAC data
set_property -dict { PACKAGE_PIN AA6  IOSTANDARD LVCMOS33 } [get_ports { o_ac_bclk }]  ; # AC-GPIO2
set_property -dict { PACKAGE_PIN Y6   IOSTANDARD LVCMOS33 } [get_ports { o_ac_lrclk }] ; # AC-GPIO3
set_property -dict { PACKAGE_PIN AB2  IOSTANDARD LVCMOS33 } [get_ports { o_ac_mclk }]  ; # AC-MCLK
set_property -dict { PACKAGE_PIN AB4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_scl }] ; # AC-SCK
set_property -dict { PACKAGE_PIN AB5  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_sda }] ; # AC-SDA

## Board I/O: the button is synchronised; LEDs, the VGA ladder and the codec's pins (MCLK
## forwarded by an ODDR, I2S and I2C far slower than the clock) have no timing requirement
set_false_path -from [get_ports { i_btn_c i_sw0 i_sw1 i_sw5 i_sw6 i_btn_u i_btn_d io_ac_scl io_ac_sda }]
set_false_path -to   [get_ports { o_led[*] o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]
set_false_path -to   [get_ports { o_ac_adr0 o_ac_adr1 o_ac_sdata o_ac_bclk o_ac_lrclk o_ac_mclk io_ac_scl io_ac_sda }]

## iCESugar PMOD-USBHOST in JC (bank 13, 3.3 V): pins measured on the board 2026-12-09
## (iadtm_ip/units/peripheral/pmod/iCESugar_usbhost). The pads' pull-downs are the host's.
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dp }] ; # JC2
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dn }] ; # JC8
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dp }] ; # JC1
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dn }] ; # JC7

## USB is oversampled (a synchroniser on each pad), and the buttons cross from the 48 MHz
## USB clock to the PS1 clock through two flops a bit (zedboard_usb_pad)
set_false_path -from [get_ports { io_usb* }]
set_false_path -to   [get_ports { io_usb* }]
set_false_path -to   [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_meta_reg* }]

## Digilent PmodSD in JA (bank 13, 3.3 V): as ../../tg16/syn/tg16_duo_zedboard.xdc
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports { o_sd_cs }]   ; # JA1 CS
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports { o_sd_mosi }] ; # JA2 MOSI
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { i_sd_miso }] ; # JA3 MISO
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 } [get_ports { o_sd_sclk }] ; # JA4 SCLK

## The SD card's SPI moves at most every 3 PS1 clocks (tg16_sd_disc samples MISO 2 clocks,
## 59 ns, after the falling edge), and its setup is slower still
set_false_path -to   [get_ports { o_sd_cs o_sd_mosi o_sd_sclk }]
set_false_path -from [get_ports { i_sd_miso }]
