//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng.sv
//  Module:      ng
//  Description:
//      Neo Geo system board: the mot_68000 on the master clock, ng_clkgen's enables,
//      ng_cpu_map's decode and wait states, and the 64 KiB work RAM (Gate 1); ng_io's
//      joypads, status and system latches, ng_irq's levels 1-3 with REG_IRQACK, and
//      ng_watchdog (Gate 2); the Z80 at master / 6 with ng_zmc's banking, latches and
//      NMI gate, its 2 KiB RAM, and ng_ym2610's registers and timers on its /INT (Gate
//      3); ng_lspc's registers, VRAM, raster counters, timer and V-blank interrupts,
//      and ng_palette's two banks (Gate 4); ng_fix's fix layer from the S ROM and
//      ng_vout's colors and syncs (Gate 5); ng_sprite's sprites, from the C ROM through
//      a request and acknowledge port, one tile row a request (Gate 6); ng_snd_mix's stereo mix of the YM2610's
//      FM, ADPCM-A, ADPCM-B and SSG (Gate 8); ng_cart's P ROM bank latch and request and
//      acknowledge P ROM port, ng_fix's request and acknowledge S ROM port, one tile
//      row a request, ng_zmc's request and acknowledge M ROM port, which holds the
//      Z80 in /WAIT until the byte comes, and the YM2610's request and acknowledge V ROM
//      ports for ADPCM-A and ADPCM-B, whose outputs come late in each sample (Gate 7). The system ROM is read through a
//      synchronous port (the bench supplies behavioral models). The memory card is a
//      port, so a bench can stand in for it. i_irq_vblank and i_irq_timer add
//      interrupt requests to the LSPC's (a board ties them low; the Gate 2 bench uses
//      them). /BERR and bus arbitration are idle, and the Z80's /BUSRQ is never
//      asserted.
//
//      Resets: i_rst_n is the board reset. The system reset, which the 68000, the map,
//      ng_io, ng_irq, the Z80, ng_zmc, ng_ym2610 and ng_lspc take, is i_rst_n or the
//      watchdog's pulse; ng_clkgen and the watchdog take only i_rst_n, and the RAMs
//      (work RAM, Z80 RAM, VRAM, palette) keep their contents across both.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer MASTER_HZ   = 24167829,   // Master clock in Hz (AES; MVS is 24 MHz)
    parameter integer WDOG_PERIOD = 3244032     // Watchdog: master clocks without a kick
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, 24.167829 MHz on AES
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Clock enables                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce_ym,              // YM2610 enable, master / 3
    output logic          o_ce_pix,             // Pixel enable, master / 4
    output logic          o_ce_z80,             // Z80 enable, master / 6
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_romwait,            // 1: one wait state on $000000-$0FFFFF
    input  wire  [ 1:0]   i_pwait,              // Wait states on $200000-$2FFFFF
    output logic          o_prom_rd,            // P ROM read cycle (a monitor)
    output logic          o_prom_req,           // Pulse: read the word at o_prom_adr
    output logic [23:1]   o_prom_adr,           // P ROM word address, banked (ng_cart)
    input  wire           i_prom_ack,           // Pulse, a clock or more after the request
    input  wire  [15:0]   i_prom_dat,           // P ROM data, with i_prom_ack
    output logic          o_pbank_wr,           // Write pulse to $200000-$2FFFFF
    input  wire  [ 1:0]   i_cart_type,          // P ROM banking (see ng_cart); static
    input  wire           i_fix_banked,         // S ROM banked by row (ng_fix_bank); static
    //------------------------------------------//---------------------------------------
    // System ROM                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_srom_rd,            // System ROM read cycle
    output logic [16:1]   o_srom_adr,           // System ROM word address
    input  wire  [15:0]   i_srom_dat,           // System ROM data, valid by the end of S6
    //------------------------------------------//---------------------------------------
    // Devices of later gates                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 4:0]   o_dev_sel,            // One-hot {MCARD, PAL, LSPC, SYS, IO}
    output logic          o_dev_rd,             // Read pulse
    output logic          o_dev_wr,             // Write pulse
    output logic [21:1]   o_dev_adr,            // Word offset within the device
    output logic [ 1:0]   o_dev_be,             // Byte enables {even, odd}
    output logic [15:0]   o_dev_dat,            // Write data
    input  wire  [15:0]   i_mcard_dat,          // Memory card read data
    //------------------------------------------//---------------------------------------
    // Joypads and status (ng_io)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 7:0]   i_p1_n,               // P1 D, C, B, A, right, left, down, up
    input  wire  [ 7:0]   i_p2_n,               // P2, as P1
    input  wire  [ 1:0]   i_start_n,            // Start {P2, P1}
    input  wire  [ 1:0]   i_select_n,           // Select {P2, P1}
    input  wire  [ 7:0]   i_status_a,           // REG_STATUS_A
    output logic [ 2:0]   o_p1_out,             // P1 port outputs (REG_POUTPUT D2-D0)
    output logic [ 2:0]   o_p2_out,             // P2 port outputs (REG_POUTPUT D5-D3)
    output logic [ 2:0]   o_crdbank,            // REG_CRDBANK
    output logic [ 7:0]   o_sys_latch,          // System latch bits (see ng_io)
    //------------------------------------------//---------------------------------------
    // M ROM (Z80 program, cartridge)           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mrom_req,           // Pulse: read the byte at o_mrom_adr
    output logic [18:0]   o_mrom_adr,           // M ROM byte address (512 KiB), held
    input  wire           i_mrom_ack,           // Pulse: byte ready, 1+ clocks after
    input  wire  [ 7:0]   i_mrom_dat,           // M ROM byte, valid with i_mrom_ack
    //------------------------------------------//---------------------------------------
    // Video (ng_lspc, ng_palette)              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pal,                // Mode pin: 1 = 312 lines, latched at reset
    output logic          o_fixrom_req,         // S ROM (fix tiles): read a tile row
    output logic [16:0]   o_fixrom_adr,         // S ROM row: {bank, tile, row}
    input  wire           i_fixrom_ack,         // S ROM row ready, 1-29 clocks after
    input  wire  [31:0]   i_fixrom_dat,         // The row's 4 bytes (see ng_fix)
    output logic          o_crom_req,           // C ROM (sprite tiles): read a tile row
    output logic [23:0]   o_crom_adr,           // C ROM row: {tile number, row}
    input  wire           i_crom_ack,           // C ROM row ready, 1-12 clocks after
    input  wire  [63:0]   i_crom_dat,           // The row's 8 bytes (see ng_sprite)
    output logic          o_vid_ce,             // Pulse: the video outputs are a new pixel
    output logic          o_vid_de,             // Active picture
    output logic          o_vid_hs,             // Horizontal sync, active high
    output logic          o_vid_vs,             // Vertical sync, active high
    output logic [ 7:0]   o_vid_r,              // Red
    output logic [ 7:0]   o_vid_g,              // Green
    output logic [ 7:0]   o_vid_b,              // Blue
    //------------------------------------------//---------------------------------------
    // Sound (ng_ym2610)                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_snd_ssg_tick,       // Pulse: an SSG clock (2 MHz)
    output logic [15:0]   o_snd_ssg,            // SSG output, unsigned
    output logic          o_snd_adpcma_tick,    // Pulse: an ADPCM-A sample (18.5 kHz)
    output logic signed [18:0] o_snd_adpcma_l,  // ADPCM-A left sum
    output logic signed [18:0] o_snd_adpcma_r,  // ADPCM-A right sum
    output logic          o_vrom_req,           // V ROM (ADPCM-A): pulse, read a byte
    output logic [23:0]   o_vrom_adr,           // V ROM byte address, held until the ack
    input  wire           i_vrom_ack,           // Byte ready, 1-198 clocks after
    input  wire  [ 7:0]   i_vrom_dat,           // V ROM byte, valid with i_vrom_ack
    output logic          o_snd_adpcmb_tick,    // Pulse: an ADPCM-B sample (55.5 kHz)
    output logic signed [15:0] o_snd_adpcmb_l,  // ADPCM-B left
    output logic signed [15:0] o_snd_adpcmb_r,  // ADPCM-B right
    output logic          o_vromb_req,          // ADPCM-B ROM (the board may share the
    output logic [23:0]   o_vromb_adr,          // V ROM): pulse, read the byte; held
    input  wire           i_vromb_ack,          // Byte ready, 1-382 clocks after
    input  wire  [ 7:0]   i_vromb_dat,          // Its byte, valid with i_vromb_ack
    output logic          o_snd_fm_tick,        // Pulse: an FM sample (55.5 kHz)
    output logic signed [17:0] o_snd_fm_l,      // FM left, the sum of its 4 channels
    output logic signed [17:0] o_snd_fm_r,      // FM right
    output logic          o_snd_tick,           // Pulse: a mixed sample (55.5 kHz)
    output logic signed [15:0] o_snd_l,         // ng_snd_mix: all four, left
    output logic signed [15:0] o_snd_r,         // ng_snd_mix: all four, right
    //------------------------------------------//---------------------------------------
    // Extra interrupt requests                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_irq_vblank,         // One-clock pulse: level 1, OR'd with the LSPC
    input  wire           i_irq_timer,          // One-clock pulse: level 2, OR'd with the LSPC
    //------------------------------------------//---------------------------------------
    // Bus monitor                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mon_as_n,           // /AS
    output logic          o_mon_rd_wr_n,        // R/W
    output logic          o_mon_uds_n,          // /UDS
    output logic          o_mon_lds_n,          // /LDS
    output logic [23:1]   o_mon_adr,            // A23-A1
    output logic [ 2:0]   o_mon_fc,             // FC2-FC0
    output logic [15:0]   o_mon_dat,            // Resolved data bus
    output logic          o_mon_dtack_n,        // /DTACK
    output logic [ 3:0]   o_mon_region,         // ng_cpu_map region code
    output logic          o_mon_bios_vec,       // Vector latch
    output logic [ 2:0]   o_mon_pbank,          // P ROM bank latch (ng_cart)
    output logic          o_mon_fix_late,       // Pulse: an S ROM row came too late
    output logic          o_mon_spr_late,       // Pulse: a sprite line was not finished
    output logic          o_mon_vrom_late,      // Pulse: an ADPCM sample's reads were late
    output logic [ 2:0]   o_mon_ipl_n,          // /IPL2-0
    output logic [ 3:1]   o_mon_irq_pend,       // Pending levels {3, 2, 1}
    output logic          o_mon_rst_n,          // System reset (board or watchdog)
    output logic          o_mon_wdog_fired,     // Pulse: the watchdog started a reset
    output logic [ 8:0]   o_mon_line,           // LSPC line counter
    output logic [ 8:0]   o_mon_hcnt,           // LSPC pixel in the line
    output logic          o_mon_frame_start,    // Pulse: a frame starts
    output logic          o_mon_lspc_vblank,    // Pulse: the LSPC's V-blank interrupt
    output logic          o_mon_lspc_timer,     // Pulse: the LSPC's timer event
    output logic [ 2:0]   o_mon_auto_anim,      // Auto-animation counter
    output logic          o_mon_snd_cmd_wr,     // Write pulse to REG_SOUND
    output logic [ 7:0]   o_mon_snd_cmd,        // The command byte
    output logic [15:0]   o_zmon_adr,           // Z80 A15-A0
    output logic [ 7:0]   o_zmon_rdat,          // Z80 read data
    output logic [ 7:0]   o_zmon_wdat,          // Z80 write data
    output logic          o_zmon_m1_n,          // Z80 /M1
    output logic          o_zmon_mreq_n,        // Z80 /MREQ
    output logic          o_zmon_iorq_n,        // Z80 /IORQ
    output logic          o_zmon_rd_n,          // Z80 /RD
    output logic          o_zmon_wr_n,          // Z80 /WR
    output logic          o_zmon_nmi_n,         // Z80 /NMI
    output logic          o_zmon_int_n,         // Z80 /INT (YM2610 /IRQ)
    output logic          o_zmon_halt_n,        // Z80 /HALT
    output logic          o_zmon_wait_n,        // Z80 /WAIT (an M ROM read awaits its ack)
    output logic [ 7:0]   o_zmon_reply,         // Reply latch
    output logic [31:0]   o_zmon_banks,         // ng_zmc banks {3, 2, 1, 0}
    output logic [ 1:0]   o_zmon_ym_flags,      // YM2610 timer flags {B, A}
    output logic          o_zmon_ym_tick,       // YM2610 timer A count pulse
    output logic          o_halted              // The 68000 halted (double bus fault)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer WRAM_WORDS = 32768;      // 64 KiB of 16-bit words
    localparam integer WRAM_ABITS = 15;         // Word address width

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // 68000 bus
    wire          w_as_n;                       // /AS
    wire          w_rd_wr_n;                    // R/W
    wire          w_uds_n;                      // /UDS
    wire          w_lds_n;                      // /LDS
    wire  [23:1]  w_adr;                        // A23-A1
    wire  [ 2:0]  w_fc;                         // FC2-FC0
    tri   [15:0]  w_dat;                        // Data bus
    tri1          w_halt_n;                     // /HALT, pulled up as on the board
    wire          w_dtack_n;                    // /DTACK from the map
    wire          w_vpa_n;                      // /VPA from the map
    wire  [15:0]  w_map_dat;                    // Read data from the map
    wire          w_map_oe;                     // The map drives the data bus
    // Cartridge (ng_cart)
    wire          w_prom_ready;                 // The P ROM read's word has arrived
    wire  [15:0]  w_prom_dat;                   // Its word
    // Work RAM
    wire  [15:1]  w_wram_adr;                   // Word address
    wire          w_wram_wr;                    // Write pulse
    wire  [15:0]  w_wram_dat;                   // Registered read data
    wire  [ 1:0]  w_be;                         // Byte enables
    // Devices
    wire  [15:0]  w_io_dat;                     // ng_io I/O read data
    wire  [15:0]  w_sys_dat;                    // ng_io system latch read data
    wire          w_wdog_kick;                  // Write to REG_DIPSW
    wire  [ 2:0]  w_ipl_n;                      // /IPL2-0 from ng_irq
    wire          w_sys_rst_n;                  // System reset (board or watchdog)
    wire          w_snd_cmd_wr;                 // 68000 write to REG_SOUND
    wire  [ 7:0]  w_snd_cmd;                    // The command byte
    wire  [ 7:0]  w_snd_reply;                  // Z80 reply
    // Z80 bus
    wire  [15:0]  w_z_adr;                      // A15-A0
    wire  [ 7:0]  w_z_wdat;                     // Write data
    wire  [ 7:0]  w_z_rdat;                     // Read data from ng_zmc
    wire          w_z_m1_n;                     // /M1
    wire          w_z_mreq_n;                   // /MREQ
    wire          w_z_iorq_n;                   // /IORQ
    wire          w_z_rd_n;                     // /RD
    wire          w_z_wr_n;                     // /WR
    wire          w_z_halt_n;                   // /HALT
    wire          w_z_nmi_n;                    // /NMI from ng_zmc
    wire          w_z_wait_n;                   // /WAIT from ng_zmc (M ROM reads)
    wire          w_adpcma_late;                // ADPCM-A missed its output time
    wire          w_adpcmb_late;                // ADPCM-B missed its output time
    wire          w_z_int_n;                    // /INT from ng_ym2610
    wire  [10:0]  w_zram_adr;                   // Z80 RAM address
    wire          w_zram_wr;                    // Z80 RAM write pulse
    wire  [ 7:0]  w_zram_dat;                   // Z80 RAM read data
    wire          w_ym_wr;                      // YM2610 write pulse
    wire  [ 1:0]  w_ym_a;                       // YM2610 port
    wire  [ 7:0]  w_ym_dat;                     // YM2610 read data
    // Video
    wire  [15:0]  w_lspc_dat;                   // LSPC read data
    wire  [15:0]  w_pal_dat;                    // Palette read data
    wire          w_lspc_vblank;                // LSPC V-blank interrupt pulse
    wire          w_lspc_timer;                 // LSPC timer interrupt pulse
    wire  [ 7:0]  w_sys_latch;                  // System latch (palette bank: bit 7)
    wire  [15:0]  w_vr_adr;                     // Slow VRAM read port address
    wire  [15:0]  w_vr_dat;                     // Slow VRAM read port data
    wire          w_vw_wr;                      // The 68000 writes slow VRAM
    wire  [14:0]  w_vw_adr;                     // ... at this address
    wire  [ 1:0]  w_fix_bank;                   // S ROM bank of this line (ng_fix_bank)
    wire  [14:0]  w_fix_row;                    // ng_fix: {tile, row}
    wire          w_fix_vr_req;                 // ng_fix takes the slow port this clock
    wire  [15:0]  w_fix_vr_adr;                 // ng_fix: its address
    wire  [14:0]  w_spr_vs_adr;                 // ng_sprite: slow VRAM address
    wire  [10:0]  w_vf_adr;                     // Fast VRAM read port address (ng_sprite)
    wire  [15:0]  w_vf_dat;                     // Fast VRAM read port data
    wire          w_auto_anim_off;              // REG_LSPCMODE D3
    wire          w_spr_opaque;                 // ng_sprite: a sprite pixel
    wire  [11:0]  w_spr_idx;                    // ng_sprite: {palette, color}
    wire          w_pal_mode;                   // 312-line mode
    wire          w_fix_de;                     // ng_fix: active pixel
    wire          w_fix_opaque;                 // ng_fix: opaque fix pixel
    wire  [ 7:0]  w_fix_idx;                    // ng_fix: {palette, color}
    wire  [11:0]  w_vid_pal_idx;                // ng_vout: palette index
    wire  [15:0]  w_vid_pal_color;              // ng_palette: video color

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_dat          = w_map_oe ? w_map_dat : 16'hzzzz;
    assign o_dev_be       = w_be;
    assign o_dev_dat      = w_dat;
    assign o_mon_as_n     = w_as_n;
    assign o_mon_rd_wr_n  = w_rd_wr_n;
    assign o_mon_uds_n    = w_uds_n;
    assign o_mon_lds_n    = w_lds_n;
    assign o_mon_adr      = w_adr;
    assign o_mon_fc       = w_fc;
    assign o_mon_dat      = w_dat;
    assign o_mon_dtack_n  = w_dtack_n;
    assign o_mon_ipl_n    = w_ipl_n;
    assign o_mon_rst_n    = w_sys_rst_n;
    assign o_sys_latch    = w_sys_latch;
    assign o_mon_lspc_vblank = w_lspc_vblank;
    assign o_mon_snd_cmd_wr = w_snd_cmd_wr;
    assign o_mon_snd_cmd  = w_snd_cmd;
    assign o_zmon_adr     = w_z_adr;
    assign o_zmon_rdat    = w_z_rdat;
    assign o_zmon_wdat    = w_z_wdat;
    assign o_zmon_m1_n    = w_z_m1_n;
    assign o_zmon_mreq_n  = w_z_mreq_n;
    assign o_zmon_iorq_n  = w_z_iorq_n;
    assign o_zmon_rd_n    = w_z_rd_n;
    assign o_zmon_wr_n    = w_z_wr_n;
    assign o_zmon_nmi_n   = w_z_nmi_n;
    assign o_zmon_int_n   = w_z_int_n;
    assign o_zmon_halt_n  = w_z_halt_n;
    assign o_zmon_wait_n  = w_z_wait_n;
    assign o_mon_vrom_late = w_adpcma_late | w_adpcmb_late;
    // The slow VRAM read port: ng_fix in its map clock, ng_sprite in the others.
    assign w_vr_adr       = w_fix_vr_req ? w_fix_vr_adr : {1'b0, w_spr_vs_adr};
    assign o_fixrom_adr   = {w_fix_bank, w_fix_row};
    assign o_zmon_reply   = w_snd_reply;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    ng_clkgen
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .MASTER_HZ          ( MASTER_HZ         )) // Master clock in Hz
    u_ng_clkgen                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and enables                      // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .o_ce_ym            ( o_ce_ym           ), // [O][1]  Master / 3
        .o_ce_pix           ( o_ce_pix          ), // [O][1]  Master / 4
        .o_ce_z80           ( o_ce_z80          ), // [O][1]  Master / 6
        .o_phase            (                   )); // [O][4]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    // The RESET instruction's output, /BG, E, /VMA, o_clk, o_bus_oe_n and o_adr_oe_n are unused until
    // later gates (there is no other bus master, and no M6800 peripheral).
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 #(
        .HALT_INPUT         ( 0                 )  // Nothing else drives /HALT; tri1 is not built
    ) u_mot_68000
    (   //-----------------------------------------//------------------------------------
        // 68000 pins                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  One bus state per clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  /RESET
        .i_ce               ( 1'b1              ), // [I][1]  Clock enable: every clock
        .o_rst_n            (                   ), // [O][1]  RESET instruction
        .o_as_n             ( w_as_n            ), // [O][1]  /AS
        .o_rd_wr_n          ( w_rd_wr_n         ), // [O][1]  R/W
        .o_uds_n            ( w_uds_n           ), // [O][1]  /UDS
        .o_lds_n            ( w_lds_n           ), // [O][1]  /LDS
        .i_dtack_n          ( w_dtack_n         ), // [I][1]  /DTACK
        .o_adr              ( w_adr             ), // [O][23] A23-A1
        .t_dat              ( w_dat             ), // [IO][16] D15-D0
        .o_fc               ( w_fc              ), // [O][3]  FC2-FC0
        .i_ipl_n            ( w_ipl_n           ), // [I][3]  ng_irq
        .i_berr_n           ( 1'b1              ), // [I][1]  Every cycle gets /DTACK
        .t_halt_n           ( w_halt_n          ), // [IO][1] /HALT
        .i_br_n             ( 1'b1              ), // [I][1]  No other bus master
        .o_bg_n             (                   ), // [O][1]  /BG
        .i_bgack_n          ( 1'b1              ), // [I][1]  /BGACK
        .o_e                (                   ), // [O][1]  E
        .o_vma_n            (                   ), // [O][1]  /VMA
        .i_vpa_n            ( w_vpa_n           ), // [I][1]  Autovector on IACK
        .o_clk              (                   ), // [O][1]  CPU clock
        .o_bus_oe_n         (                   ),  // [O][1]  Pad float control
        .o_adr_oe_n         (                   ), // [O][1]  Address pad float control
        .o_halted           ( o_halted          )); // [O][1]  Double bus fault (not from w_halt_n: no tri1 in an FPGA)
    /* verilator lint_on PINCONNECTEMPTY */

    /* verilator lint_off PINCONNECTEMPTY */
    ng_cpu_map u_ng_cpu_map                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        //-----------------------------------------//------------------------------------
        // 68000 bus                               //
        //-----------------------------------------//------------------------------------
        .i_as_n             ( w_as_n            ), // [I][1]  /AS
        .i_rd_wr_n          ( w_rd_wr_n         ), // [I][1]  R/W
        .i_uds_n            ( w_uds_n           ), // [I][1]  /UDS
        .i_lds_n            ( w_lds_n           ), // [I][1]  /LDS
        .i_adr              ( w_adr             ), // [I][23] A23-A1
        .i_fc               ( w_fc              ), // [I][3]  FC2-FC0
        .o_dtack_n          ( w_dtack_n         ), // [O][1]  /DTACK
        .o_vpa_n            ( w_vpa_n           ), // [O][1]  /VPA
        .o_dat              ( w_map_dat         ), // [O][16] Read data
        .o_dat_oe           ( w_map_oe          ), // [O][1]  Drive the data bus
        //-----------------------------------------//------------------------------------
        // Cartridge waits and status              //
        //-----------------------------------------//------------------------------------
        .i_romwait          ( i_romwait         ), // [I][1]  ROMWAIT
        .i_pwait            ( i_pwait           ), // [I][2]  PWAIT
        .o_region           ( o_mon_region      ), // [O][4]  Region code
        .o_bios_vec         ( o_mon_bios_vec    ), // [O][1]  Vector latch
        //-----------------------------------------//------------------------------------
        // ROMs and work RAM                       //
        //-----------------------------------------//------------------------------------
        .o_prom_rd          ( o_prom_rd         ), // [O][1]  P ROM read
        .o_prom_adr         (                   ), // [O][23] Unbanked; ng_cart's is used
        .i_prom_dat         ( w_prom_dat        ), // [I][16] P ROM data
        .i_prom_ready       ( w_prom_ready      ), // [I][1]  P ROM word arrived
        .o_pbank_wr         ( o_pbank_wr        ), // [O][1]  Bank write pulse
        .o_srom_rd          ( o_srom_rd         ), // [O][1]  System ROM read
        .o_srom_adr         ( o_srom_adr        ), // [O][16] System ROM word address
        .i_srom_dat         ( i_srom_dat        ), // [I][16] System ROM data
        .o_wram_adr         ( w_wram_adr        ), // [O][15] Work RAM word address
        .o_wram_wr          ( w_wram_wr         ), // [O][1]  Work RAM write pulse
        .i_wram_dat         ( w_wram_dat        ), // [I][16] Work RAM data
        //-----------------------------------------//------------------------------------
        // Devices                                 //
        //-----------------------------------------//------------------------------------
        .o_dev_sel          ( o_dev_sel         ), // [O][5]  Device select
        .o_dev_rd           ( o_dev_rd          ), // [O][1]  Read pulse
        .o_dev_wr           ( o_dev_wr          ), // [O][1]  Write pulse
        .o_dev_adr          ( o_dev_adr         ), // [O][21] Device offset
        .o_be               ( w_be              ), // [O][2]  Byte enables
        .i_io_dat           ( w_io_dat          ), // [I][16] I/O data
        .i_sys_dat          ( w_sys_dat         ), // [I][16] System latch data
        .i_lspc_dat         ( w_lspc_dat        ), // [I][16] LSPC data
        .i_pal_dat          ( w_pal_dat         ), // [I][16] Palette data
        .i_mcard_dat        ( i_mcard_dat       )); // [I][16] Memory card data
    /* verilator lint_on PINCONNECTEMPTY */

    ng_cart u_ng_cart                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_rd               ( o_prom_rd         ), // [I][1]  P ROM read cycle
        .i_adr              ( w_adr             ), // [I][23] A23-A1
        .i_pbank_wr         ( o_pbank_wr        ), // [I][1]  Write to $200000-$2FFFFF
        .i_wdat             ( w_dat             ), // [I][16] Write data
        .i_type             ( i_cart_type       ), // [I][2]  Cartridge type
        .o_ready            ( w_prom_ready      ), // [O][1]  Word arrived
        .o_dat              ( w_prom_dat        ), // [O][16] Word
        .o_bank             ( o_mon_pbank       ), // [O][3]  Bank latch
        .o_prom_req         ( o_prom_req        ), // [O][1]  Request
        .o_prom_adr         ( o_prom_adr        ), // [O][23] Banked word address
        .i_prom_ack         ( i_prom_ack        ), // [I][1]  Acknowledge
        .i_prom_dat         ( i_prom_dat        )); // [I][16] Data

    ng_io u_ng_io                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        //-----------------------------------------//------------------------------------
        // Device bus                              //
        //-----------------------------------------//------------------------------------
        .i_io_sel           ( o_dev_sel[0]      ), // [I][1]  $300000-$39FFFF
        .i_sys_sel          ( o_dev_sel[1]      ), // [I][1]  $3A0000-$3A001F
        .i_wr               ( o_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[19:1]   ), // [I][19] Word offset
        .i_be               ( w_be              ), // [I][2]  Byte enables
        .i_dat              ( w_dat             ), // [I][16] Write data
        .o_io_dat           ( w_io_dat          ), // [O][16] I/O read data
        .o_sys_dat          ( w_sys_dat         ), // [O][16] System latch read data
        //-----------------------------------------//------------------------------------
        // Joypads, status, outputs                //
        //-----------------------------------------//------------------------------------
        .i_p1_n             ( i_p1_n            ), // [I][8]  P1 joypad
        .i_p2_n             ( i_p2_n            ), // [I][8]  P2 joypad
        .i_start_n          ( i_start_n         ), // [I][2]  Start buttons
        .i_select_n         ( i_select_n        ), // [I][2]  Select buttons
        .i_status_a         ( i_status_a        ), // [I][8]  REG_STATUS_A
        .o_p1_out           ( o_p1_out          ), // [O][3]  P1 port outputs
        .o_p2_out           ( o_p2_out          ), // [O][3]  P2 port outputs
        .o_crdbank          ( o_crdbank         ), // [O][3]  REG_CRDBANK
        //-----------------------------------------//------------------------------------
        // Z80 and system                          //
        //-----------------------------------------//------------------------------------
        .o_snd_cmd_wr       ( w_snd_cmd_wr      ), // [O][1]  REG_SOUND write pulse
        .o_snd_cmd          ( w_snd_cmd         ), // [O][8]  Command byte
        .i_snd_reply        ( w_snd_reply       ), // [I][8]  Z80 reply
        .o_wdog_kick        ( w_wdog_kick       ), // [O][1]  REG_DIPSW write pulse
        .o_sys_latch        ( w_sys_latch       )); // [O][8]  System latch

    ng_irq u_ng_irq                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        //-----------------------------------------//------------------------------------
        // Sources, REG_IRQACK and the 68000       //
        //-----------------------------------------//------------------------------------
        .i_vblank           ( w_lspc_vblank || i_irq_vblank ), // [I][1] Level 1 pulse
        .i_timer            ( w_lspc_timer || i_irq_timer   ), // [I][1] Level 2 pulse
        .i_lspc_sel         ( o_dev_sel[2]      ), // [I][1]  $3C0000-$3C000F
        .i_wr               ( o_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[3:1]    ), // [I][3]  LSPC word offset
        .i_dat              ( w_dat[2:0]        ), // [I][3]  D2-D0
        .o_ipl_n            ( w_ipl_n           ), // [O][3]  /IPL2-0
        .o_pending          ( o_mon_irq_pend    )); // [O][3]  Pending levels

    ng_watchdog
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .PERIOD             ( WDOG_PERIOD       )) // Master clocks without a kick
    u_ng_watchdog                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Board reset, active-low
        .i_kick             ( w_wdog_kick       ), // [I][1]  REG_DIPSW write pulse
        .o_rst_n            ( w_sys_rst_n       ), // [O][1]  System reset
        .o_fired            ( o_mon_wdog_fired  )); // [O][1]  A reset started

    // The Z80 sound CPU on the master clock at master / 6.
    /* verilator lint_off PINCONNECTEMPTY */
    z80 u_z80                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Z80 pins                                // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset
        .i_ce               ( o_ce_z80          ), // [I][1]  Master / 6
        .i_wait_n           ( w_z_wait_n        ), // [I][1]  ng_zmc: M ROM reads
        .i_int_n            ( w_z_int_n         ), // [I][1]  YM2610 /IRQ
        .i_nmi_n            ( w_z_nmi_n         ), // [I][1]  ng_zmc
        .i_busrq_n          ( 1'b1              ), // [I][1]  No other bus master
        .i_dat              ( w_z_rdat          ), // [I][8]  Read data
        .o_dat              ( w_z_wdat          ), // [O][8]  Write data
        .o_adr              ( w_z_adr           ), // [O][16] A15-A0
        .o_m1_n             ( w_z_m1_n          ), // [O][1]  /M1
        .o_mreq_n           ( w_z_mreq_n        ), // [O][1]  /MREQ
        .o_iorq_n           ( w_z_iorq_n        ), // [O][1]  /IORQ
        .o_rd_n             ( w_z_rd_n          ), // [O][1]  /RD
        .o_wr_n             ( w_z_wr_n          ), // [O][1]  /WR
        .o_rfsh_n           (                   ), // [O][1]  /RFSH (no DRAM)
        .o_halt_n           ( w_z_halt_n        ), // [O][1]  /HALT
        .o_busak_n          (                   )); // [O][1]  /BUSAK
    /* verilator lint_on PINCONNECTEMPTY */

    /* verilator lint_off PINCONNECTEMPTY */
    ng_zmc u_ng_zmc                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        //-----------------------------------------//------------------------------------
        // Z80 bus                                 //
        //-----------------------------------------//------------------------------------
        .i_adr              ( w_z_adr           ), // [I][16] A15-A0
        .i_dat              ( w_z_wdat          ), // [I][8]  Write data
        .i_m1_n             ( w_z_m1_n          ), // [I][1]  /M1
        .i_mreq_n           ( w_z_mreq_n        ), // [I][1]  /MREQ
        .i_iorq_n           ( w_z_iorq_n        ), // [I][1]  /IORQ
        .i_rd_n             ( w_z_rd_n          ), // [I][1]  /RD
        .i_wr_n             ( w_z_wr_n          ), // [I][1]  /WR
        .o_dat              ( w_z_rdat          ), // [O][8]  Read data
        .o_nmi_n            ( w_z_nmi_n         ), // [O][1]  /NMI
        //-----------------------------------------//------------------------------------
        // Memories and YM2610                     //
        //-----------------------------------------//------------------------------------
        .o_mrom_req         ( o_mrom_req        ), // [O][1]  M ROM read request
        .o_mrom_adr         ( o_mrom_adr        ), // [O][19] M ROM byte address
        .i_mrom_ack         ( i_mrom_ack        ), // [I][1]  M ROM byte ready
        .i_mrom_dat         ( i_mrom_dat        ), // [I][8]  M ROM data
        .o_wait_n           ( w_z_wait_n        ), // [O][1]  /WAIT to the Z80
        .o_zram_adr         ( w_zram_adr        ), // [O][11] Z80 RAM address
        .o_zram_wr          ( w_zram_wr         ), // [O][1]  Z80 RAM write pulse
        .i_zram_dat         ( w_zram_dat        ), // [I][8]  Z80 RAM data
        .o_ym_wr            ( w_ym_wr           ), // [O][1]  YM2610 write pulse
        .o_ym_a             ( w_ym_a            ), // [O][2]  YM2610 port
        .i_ym_dat           ( w_ym_dat          ), // [I][8]  YM2610 read data
        //-----------------------------------------//------------------------------------
        // 68000 side and status                   //
        //-----------------------------------------//------------------------------------
        .i_cmd_wr           ( w_snd_cmd_wr      ), // [I][1]  REG_SOUND write pulse
        .i_cmd              ( w_snd_cmd         ), // [I][8]  Command byte
        .o_reply            ( w_snd_reply       ), // [O][8]  Reply
        .o_cmd              (                   ), // [O][8]  Command latch
        .o_nmi_en           (                   ), // [O][1]  NMI enabled
        .o_nmi_pend         (                   ), // [O][1]  NMI pending
        .o_banks            ( o_zmon_banks      )); // [O][32] Banks

    ng_ym2610 u_ng_ym2610                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ce               ( o_ce_ym           ), // [I][1]  Master / 3
        .i_wr               ( w_ym_wr           ), // [I][1]  Write pulse
        .i_a                ( w_ym_a            ), // [I][2]  Port
        .i_dat              ( w_z_wdat          ), // [I][8]  Write data
        .o_dat              ( w_ym_dat          ), // [O][8]  Read data
        .o_irq_n            ( w_z_int_n         ), // [O][1]  /IRQ
        .o_flags            ( o_zmon_ym_flags   ), // [O][2]  Timer flags
        .o_tick_a           ( o_zmon_ym_tick    ), // [O][1]  Timer A count
        .o_mode             (                   ), // [O][8]  Register $27
        .o_ssg_tick         ( o_snd_ssg_tick    ), // [O][1]  SSG clock
        .o_ssg              ( o_snd_ssg         ), // [O][16] SSG output
        .o_adpcma_tick      ( o_snd_adpcma_tick ), // [O][1]  ADPCM-A sample
        .o_adpcma_l         ( o_snd_adpcma_l    ), // [O][19] ADPCM-A left
        .o_adpcma_r         ( o_snd_adpcma_r    ), // [O][19] ADPCM-A right
        .o_vrom_req         ( o_vrom_req        ), // [O][1]  V ROM read request
        .o_vrom_adr         ( o_vrom_adr        ), // [O][24] V ROM address
        .i_vrom_ack         ( i_vrom_ack        ), // [I][1]  V ROM byte ready
        .i_vrom_dat         ( i_vrom_dat        ), // [I][8]  V ROM data
        .o_adpcma_late      ( w_adpcma_late     ), // [O][1]  ADPCM-A sample late
        .o_vromb_req        ( o_vromb_req       ), // [O][1]  ADPCM-B ROM read request
        .o_vromb_adr        ( o_vromb_adr       ), // [O][24] ADPCM-B ROM address
        .i_vromb_ack        ( i_vromb_ack       ), // [I][1]  ADPCM-B ROM byte ready
        .i_vromb_dat        ( i_vromb_dat       ), // [I][8]  ADPCM-B ROM data
        .o_adpcmb_late      ( w_adpcmb_late     ), // [O][1]  ADPCM-B sample late
        .o_adpcmb_tick      ( o_snd_adpcmb_tick ), // [O][1]  ADPCM-B sample
        .o_adpcmb_l         ( o_snd_adpcmb_l    ), // [O][16] ADPCM-B left
        .o_adpcmb_r         ( o_snd_adpcmb_r    ), // [O][16] ADPCM-B right
        .o_fm_tick          ( o_snd_fm_tick     ), // [O][1]  FM sample
        .o_fm_l             ( o_snd_fm_l        ), // [O][18] FM left
        .o_fm_r             ( o_snd_fm_r        )); // [O][18] FM right
    /* verilator lint_on PINCONNECTEMPTY */

    // The board mixes the chip's output with its SSG (analog on the real board).
    ng_snd_mix u_ng_snd_mix                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ssg_tick         ( o_snd_ssg_tick    ), // [I][1]  SSG sample
        .i_ssg              ( o_snd_ssg         ), // [I][16] SSG
        .i_adpcma_l         ( o_snd_adpcma_l    ), // [I][19] ADPCM-A left
        .i_adpcma_r         ( o_snd_adpcma_r    ), // [I][19] ADPCM-A right
        .i_adpcmb_l         ( o_snd_adpcmb_l    ), // [I][16] ADPCM-B left
        .i_adpcmb_r         ( o_snd_adpcmb_r    ), // [I][16] ADPCM-B right
        .i_fm_tick          ( o_snd_fm_tick     ), // [I][1]  FM sample
        .i_fm_l             ( o_snd_fm_l        ), // [I][18] FM left
        .i_fm_r             ( o_snd_fm_r        ), // [I][18] FM right
        .o_tick             ( o_snd_tick        ), // [O][1]  Mixed sample
        .o_l                ( o_snd_l           ), // [O][16] Left
        .o_r                ( o_snd_r           )); // [O][16] Right

    /* verilator lint_off PINCONNECTEMPTY */
    ng_lspc u_ng_lspc                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ce_pix           ( o_ce_pix          ), // [I][1]  Master / 4
        .i_pal              ( i_pal             ), // [I][1]  Mode pin
        //-----------------------------------------//------------------------------------
        // 68000 registers                         //
        //-----------------------------------------//------------------------------------
        .i_sel              ( o_dev_sel[2]      ), // [I][1]  $3C0000-$3C000F
        .i_wr               ( o_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[3:1]    ), // [I][3]  Register
        .i_dat              ( w_dat             ), // [I][16] Write data
        .o_dat              ( w_lspc_dat        ), // [O][16] Read data
        .i_vr_adr           ( w_vr_adr          ), // [I][16] Slow VRAM read address
        .o_vr_dat           ( w_vr_dat          ), // [O][16] Slow VRAM read data
        .o_vw_wr            ( w_vw_wr           ), // [O][1]  Slow VRAM write pulse
        .o_vw_adr           ( w_vw_adr          ), // [O][15] Its address
        .i_vf_adr           ( w_vf_adr          ), // [I][11] Fast VRAM read address
        .o_vf_dat           ( w_vf_dat          ), // [O][16] Fast VRAM read data
        //-----------------------------------------//------------------------------------
        // Interrupts and status                   //
        //-----------------------------------------//------------------------------------
        .o_irq_vblank       ( w_lspc_vblank     ), // [O][1]  Level 1 pulse
        .o_irq_timer        ( w_lspc_timer      ), // [O][1]  Level 2 pulse
        .o_timer_event      ( o_mon_lspc_timer  ), // [O][1]  Timer reached 0
        .o_line             ( o_mon_line        ), // [O][9]  Line counter
        .o_hcnt             ( o_mon_hcnt        ), // [O][9]  Pixel in the line
        .o_frame_start      ( o_mon_frame_start ), // [O][1]  Frame start pulse
        .o_pal_mode         ( w_pal_mode        ), // [O][1]  Latched mode
        .o_auto_anim        ( o_mon_auto_anim   ), // [O][3]  Auto-animation counter
        .o_auto_anim_off    ( w_auto_anim_off   )); // [O][1]  Auto-animation stopped
    /* verilator lint_on PINCONNECTEMPTY */

    ng_palette u_ng_palette                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Unused (no read reset)
        .i_sel              ( o_dev_sel[3]      ), // [I][1]  $400000-$7FFFFF
        .i_wr               ( o_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[12:1]   ), // [I][12] Word offset
        .i_be               ( w_be              ), // [I][2]  Byte enables
        .i_dat              ( w_dat             ), // [I][16] Write data
        .o_dat              ( w_pal_dat         ), // [O][16] Read data
        .i_bank             ( !w_sys_latch[7]   ), // [I][1]  REG_PALBANK1 = latch bit 7 low
        .i_vid_idx          ( w_vid_pal_idx     ), // [I][12] Video index
        .o_vid_color        ( w_vid_pal_color   )); // [O][16] Video color

    ng_fix u_ng_fix                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ce_pix           ( o_ce_pix          ), // [I][1]  Master / 4
        .i_hcnt             ( o_mon_hcnt        ), // [I][9]  Pixel in the line
        .i_line             ( o_mon_line        ), // [I][9]  Line counter
        .o_vr_req           ( w_fix_vr_req      ), // [O][1]  Slow port needed
        .o_vr_adr           ( w_fix_vr_adr      ), // [O][16] VRAM read address
        .i_vr_dat           ( w_vr_dat          ), // [I][16] VRAM read data
        .o_srom_req         ( o_fixrom_req      ), // [O][1]  S ROM row request
        .o_srom_adr         ( w_fix_row         ), // [O][15] S ROM row: {tile, row}
        .i_srom_ack         ( i_fixrom_ack      ), // [I][1]  S ROM row ready
        .i_srom_dat         ( i_fixrom_dat      ), // [I][32] S ROM row bytes
        .o_de               ( w_fix_de          ), // [O][1]  Active pixel
        .o_opaque           ( w_fix_opaque      ), // [O][1]  Opaque fix pixel
        .o_idx              ( w_fix_idx         ), // [O][8]  {palette, color}
        .o_late             ( o_mon_fix_late    )); // [O][1]  Row too late

    ng_fix_bank u_ng_fix_bank                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ena              ( i_fix_banked      ), // [I][1]  A banked S ROM
        .i_ce_pix           ( o_ce_pix          ), // [I][1]  Master / 4
        .i_hcnt             ( o_mon_hcnt        ), // [I][9]  Pixel in the line
        .i_line             ( o_mon_line        ), // [I][9]  Line counter
        .i_vw_wr            ( w_vw_wr           ), // [I][1]  Slow VRAM write pulse
        .i_vw_adr           ( w_vw_adr          ), // [I][15] Its address
        .i_vw_dat           ( w_dat             ), // [I][16] Its data
        .o_bank             ( w_fix_bank        )); // [O][2]  S ROM bank

    /* verilator lint_off PINCONNECTEMPTY */
    ng_sprite u_ng_sprite                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ce_pix           ( o_ce_pix          ), // [I][1]  Master / 4
        .i_hcnt             ( o_mon_hcnt        ), // [I][9]  Pixel in the line
        .i_line             ( o_mon_line        ), // [I][9]  Line counter
        .i_auto_anim        ( o_mon_auto_anim   ), // [I][3]  Auto-animation counter
        .i_auto_anim_off    ( w_auto_anim_off   ), // [I][1]  Auto-animation stopped
        .o_vf_adr           ( w_vf_adr          ), // [O][11] Fast VRAM read address
        .i_vf_dat           ( w_vf_dat          ), // [I][16] Fast VRAM read data
        .o_vs_adr           ( w_spr_vs_adr      ), // [O][15] Slow VRAM read address
        .i_vs_gnt           ( !w_fix_vr_req     ), // [I][1]  Slow port granted
        .i_vs_dat           ( w_vr_dat          ), // [I][16] Slow VRAM read data
        .o_crom_req         ( o_crom_req        ), // [O][1]  C ROM row request
        .o_crom_adr         ( o_crom_adr        ), // [O][24] C ROM row: {tile, row}
        .i_crom_ack         ( i_crom_ack        ), // [I][1]  C ROM row ready
        .i_crom_dat         ( i_crom_dat        ), // [I][64] C ROM row bytes
        .o_de               (                   ), // [O][1]  Active pixel (as ng_fix's)
        .o_opaque           ( w_spr_opaque      ), // [O][1]  A sprite pixel
        .o_idx              ( w_spr_idx         ), // [O][12] {palette, color}
        .o_late             ( o_mon_spr_late    )); // [O][1]  Line not finished
    /* verilator lint_on PINCONNECTEMPTY */

    ng_vout u_ng_vout                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_sys_rst_n       ), // [I][1]  System reset, active-low
        .i_ce_pix           ( o_ce_pix          ), // [I][1]  Master / 4
        .i_hcnt             ( o_mon_hcnt        ), // [I][9]  Pixel in the line
        .i_line             ( o_mon_line        ), // [I][9]  Line counter
        .i_pal_mode         ( w_pal_mode        ), // [I][1]  312-line mode
        .i_fix_de           ( w_fix_de          ), // [I][1]  Active pixel
        .i_fix_opaque       ( w_fix_opaque      ), // [I][1]  Opaque fix pixel
        .i_fix_idx          ( w_fix_idx         ), // [I][8]  {palette, color}
        .i_spr_opaque       ( w_spr_opaque      ), // [I][1]  A sprite pixel
        .i_spr_idx          ( w_spr_idx         ), // [I][12] {palette, color}
        .i_shadow           ( w_sys_latch[0]    ), // [I][1]  REG_SHADOW
        .o_pal_idx          ( w_vid_pal_idx     ), // [O][12] Palette index
        .i_pal_color        ( w_vid_pal_color   ), // [I][16] Palette color
        .o_ce               ( o_vid_ce          ), // [O][1]  New pixel
        .o_de               ( o_vid_de          ), // [O][1]  Active picture
        .o_hs               ( o_vid_hs          ), // [O][1]  Horizontal sync
        .o_vs               ( o_vid_vs          ), // [O][1]  Vertical sync
        .o_r                ( o_vid_r           ), // [O][8]  Red
        .o_g                ( o_vid_g           ), // [O][8]  Green
        .o_b                ( o_vid_b           )); // [O][8]  Blue

    // Z80 RAM: 2 KiB, registered read of the current address.
    /* verilator lint_off PINCONNECTEMPTY */
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 8                 ), // 8-bit bytes
        .B                  ( 8                 ), // One lane
        .N                  ( 2048              ), // 2048 bytes
        .A                  ( 11                ), // 11-bit address
        .REGISTERED         ( 1'b1              )) // Block-RAM read
    u_zram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_wadr             ( w_zram_adr        ), // [I][11] Write address
        .i_wena             ( w_zram_wr         ), // [I][1]  Write pulse
        .i_wstrb            ( 1'b1              ), // [I][1]  One lane
        .i_wdat             ( w_z_wdat          ), // [I][8]  Z80 write data
        .i_radr             ( w_zram_adr        ), // [I][11] Read address
        .i_rena             ( 1'b1              ), // [I][1]  Always reading
        .i_rstrb            ( 1'b1              ), // [I][1]  Unused (READ_STRB = 0)
        .i_einj_mask        ( 8'h00             ), // [I][8]  Unused (INJECT_PORT = 0)
        .o_rdat             ( w_zram_dat        )); // [O][8]  Read data
    /* verilator lint_on PINCONNECTEMPTY */

    // Work RAM: 64 KiB, byte-lane writes, registered read of the current address.
    /* verilator lint_off PINCONNECTEMPTY */
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // 16-bit words
        .B                  ( 8                 ), // Byte lanes
        .N                  ( WRAM_WORDS        ), // 32768 words
        .A                  ( WRAM_ABITS        ), // 15-bit word address
        .REGISTERED         ( 1'b1              )) // Block-RAM read
    u_wram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_wadr             ( w_wram_adr        ), // [I][15] Write address
        .i_wena             ( w_wram_wr         ), // [I][1]  Write pulse
        .i_wstrb            ( w_be              ), // [I][2]  {even, odd} lanes
        .i_wdat             ( w_dat             ), // [I][16] Data bus
        .i_radr             ( w_wram_adr        ), // [I][15] Read address
        .i_rena             ( 1'b1              ), // [I][1]  Always reading
        .i_rstrb            ( 2'b11             ), // [I][2]  Unused (READ_STRB = 0)
        .i_einj_mask        ( 16'h0000          ), // [I][16] Unused (INJECT_PORT = 0)
        .o_rdat             ( w_wram_dat        )); // [O][16] Read data
    /* verilator lint_on PINCONNECTEMPTY */

endmodule : ng
`default_nettype wire
