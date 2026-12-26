# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# ZedBoard (xc7z020clg484-1) constraints for hdl/ss_zedboard_top.sv, the Saturn (Saturn
# Gate 3 step 4). Pin sites as the repository's other ZedBoard constraints. The PS7's DDR
# and MIO pins are the PS's own; ps7_init sets them up.

## Clock: 100 MHz GCLK. Vivado derives the MMCM's 57.23 MHz from it.
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]

## BTNC: the console's reset button (bank 34, VADJ 1.8 V)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btnc }]

## SW5 and SW6 (bank 35, VADJ), BTNU and BTND (bank 34): the volume, the scanlines and
## their amounts
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw5 }]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw6 }]
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports { i_btn_u }]
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_d }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## VGA, 4 bits a channel (bank 33), as the other consoles' constraints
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
## (Digilent digilent-xdc Zedboard-Master.xdc, "Audio Codec - Bank 13"), as the other consoles
set_property -dict { PACKAGE_PIN AB1  IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr0 }]  ; # AC-ADR0
set_property -dict { PACKAGE_PIN Y5   IOSTANDARD LVCMOS33 } [get_ports { o_ac_adr1 }]  ; # AC-ADR1
set_property -dict { PACKAGE_PIN Y8   IOSTANDARD LVCMOS33 } [get_ports { o_ac_sdata }] ; # AC-GPIO0, DAC data
set_property -dict { PACKAGE_PIN AA6  IOSTANDARD LVCMOS33 } [get_ports { o_ac_bclk }]  ; # AC-GPIO2
set_property -dict { PACKAGE_PIN Y6   IOSTANDARD LVCMOS33 } [get_ports { o_ac_lrclk }] ; # AC-GPIO3
set_property -dict { PACKAGE_PIN AB2  IOSTANDARD LVCMOS33 } [get_ports { o_ac_mclk }]  ; # AC-MCLK
set_property -dict { PACKAGE_PIN AB4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_scl }] ; # AC-SCK
set_property -dict { PACKAGE_PIN AB5  IOSTANDARD LVCMOS33 PULLUP true } [get_ports { io_ac_sda }] ; # AC-SDA

## The codec's pins: MCLK is half the fabric clock, forwarded by an ODDR; I2S and I2C move
## many master clocks apart, so none has an external timing requirement.
set_false_path -to   [get_ports { o_ac_adr0 o_ac_adr1 o_ac_sdata o_ac_bclk o_ac_lrclk o_ac_mclk io_ac_scl io_ac_sda }]
set_false_path -from [get_ports { io_ac_scl io_ac_sda }]

## The VGA ladder has no clock at the monitor's side: not timed.
set_false_path -to   [get_ports { o_vga_r[*] o_vga_g[*] o_vga_b[*] o_vga_hs o_vga_vs }]

## The buttons, the switch and the LEDs are slow and asynchronous: not timed.
set_false_path -from [get_ports { i_btnc i_sw5 i_sw6 i_btn_u i_btn_d }]
set_false_path -to   [get_ports { o_led[*] }]

## D7 (SS_SCOPE.md): every register and memory inside a hit_sh2 moves only on i_ce_sys,
## which never comes on two clocks in a row (hdl/ss_zed_core.sv), so a path that starts
## and ends inside the same SH-2 has two clocks. So does a path into an SH-2 from the
## registers that stage its inputs on i_ce_sys clocks: ss_cbus's r_m_ready and r_m_rdat
## (the bus's answer) and ss's r_m_rst_n, r_s_rst_n, r_nmi_n, r_fti_m, r_fti_s, r_irl,
## r_ivec_ready and r_ivec. Every other path (the clock enables, ss_cbus's own state, the
## devices, the SH-2s' outputs) keeps one clock. XDC has no foreach: one block per CPU.
## (get_cells -regexp found none of these: globs in a -hier filter, as for the SH-2s.)
set in_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/r_m_rst_n_reg* || NAME =~ u_core/u_ss/r_s_rst_n_reg* || NAME =~ u_core/u_ss/r_nmi_n_reg* || NAME =~ u_core/u_ss/r_fti_m_reg* || NAME =~ u_core/u_ss/r_fti_s_reg* || NAME =~ u_core/u_ss/r_irl_reg* || NAME =~ u_core/u_ss/r_ivec_ready_reg* || NAME =~ u_core/u_ss/r_ivec_reg* || NAME =~ u_core/u_ss/u_cbus/r_m_ready_reg* || NAME =~ u_core/u_ss/u_cbus/r_m_rdat_reg*) }]
set m_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_master/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $m_cells  -to $m_cells
set_multicycle_path 2 -setup -from $in_cells -to $m_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $m_cells
set_multicycle_path 1 -hold  -from $in_cells -to $m_cells
set s_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_slave/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $s_cells  -to $s_cells
set_multicycle_path 2 -setup -from $in_cells -to $s_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $s_cells
set_multicycle_path 1 -hold  -from $in_cells -to $s_cells

## Gate 7 step 1: the 68000 (mot_68000 in ss_scsp) moves only on i_ce_68k, which is
## i_ce_scsp (22.5792 MHz). INC_SCSP is less than half of 2^32, so the accumulator never
## carries on two clocks in a row and the enable is 2 or 3 clocks apart: a path that
## starts and ends inside the 68000 has two clocks. As a single-cycle design it missed by
## about 7.6 ns (the read-ahead address, as in the mot_68000 README). The paths into it
## from ss_scsp's bus bridge (r_c_done, r_c_rdat), which change on any clock, keep one.
set k_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_scsp/u_mot_68000/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $k_cells -to $k_cells
set_multicycle_path 1 -hold  -from $k_cells -to $k_cells

## Out of an SH-2: its bus outputs change only on i_ce_sys clocks and hold until the
## answer, and ss_cbus registers the grant (o_req comes from its registers only), so a
## device acts on an SH-2's address, data and enables two fabric clocks after they
## change at the earliest. So paths from an SH-2 to the devices (u_ss but the SH-2s and
## ss_cbus) and to ss_ddr have two clocks. ss_cbus's grant (r_busy, r_owner and
## r_last_slave, which read the requests directly) and the board top (the PCs) keep one
## clock. The
## master's vector fetch (o_iack, o_iack_lvl) reaches the SCU through registers that
## load on i_ce_sys only (ss.sv), so the SCU never acts on it in its first clock.
## ss_ddr_arb (u_arb) is like ss_ddr: it acts on the C-bus port only while ss_cbus's
## registered request is up, and the SH-2 holds its outputs through the cycle.
## ss_smem_axi (u_smem, sound RAM on HP2, Gate 7 step 6) is the same: an SH-2 reaches it
## through ss_cbus's registered request and the SCSP's arbiter, and it loads the address
## and data into its request register only while that request is up.
set dev_cells [get_cells -hier -filter { IS_SEQUENTIAL && ((NAME =~ u_core/u_ss/* && NAME !~ u_core/u_ss/u_sh2_* && NAME !~ u_core/u_ss/u_cbus/*) || NAME =~ u_core/u_ddr/* || NAME =~ u_core/u_arb/* || NAME =~ u_core/u_smem/*) }]
set_multicycle_path 2 -setup -from $m_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $m_cells -to $dev_cells
set_multicycle_path 2 -setup -from $s_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $s_cells -to $dev_cells
## ss_cbus's r_rdat loads a device's read data only with the device's ready, which comes
## after the registered grant, so it is two clocks from an SH-2's address too. So are
## r_done, r_lock and r_beats, which take the same ready and read an SH-2 only while
## r_busy is up; a check in ss_cbus stops the simulation if an SH-2 moves during a cycle.
set rdat_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/u_cbus/r_rdat_reg* || NAME =~ u_core/u_ss/u_cbus/r_done_reg* || NAME =~ u_core/u_ss/u_cbus/r_lock_reg* || NAME =~ u_core/u_ss/u_cbus/r_beats_reg*) }]
set_multicycle_path 2 -setup -from $m_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $m_cells -to $rdat_cells
set_multicycle_path 2 -setup -from $s_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $s_cells -to $rdat_cells
## The SH-2s' resets gate their bus outputs, so they reach the same cells the same way.
## ss_cbus has taken the bus from an SH-2 (i_m_off, from ss's r_m_on and r_s_on) at least
## a clock before its reset changes, so no device acts on the change: two clocks.
set rst_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/r_m_rst_n_reg* || NAME =~ u_core/u_ss/r_s_rst_n_reg*) }]
set_multicycle_path 2 -setup -from $rst_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $rst_cells -to $dev_cells
set_multicycle_path 2 -setup -from $rst_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $rst_cells -to $rdat_cells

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
