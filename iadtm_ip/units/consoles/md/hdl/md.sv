//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md.sv
//  Module:      md
//  Description:
//      Mega Drive / Genesis system board (Gates 1-8): md_clkgen's enables, the
//      mot_68000 at MCLK/7 on its clock enable, md_cpu_map's decode and /DTACK, the
//      64 KiB work RAM, md_io (version register and controller ports), md_irq (the
//      interrupt encoder), and the Z80 subsystem: zil_z80 at MCLK/15, md_zbus (its
//      map, RAM, bank register, BUSREQ/RESET and its window into 68000 space) and
//      md_ym2612 (the YM2612), and md_vdp (the VDP's ports, registers,
//      memories, raster timing, interrupts, DMA, and the planes and sprites
//      drawn to RGB), and md_psg and md_snd_mix (the PSG, and the YM2612 and PSG
//      as one stereo output). The cartridge is a synchronous read
//      port with a ready input, and the cartridge's /TIME region is a port a bench
//      stands in for. The 68000 boots from the cartridge: there is no BIOS and
//      no TMSS, as on an early model 1.
//
//      The I/O, Z80-space, BUSREQ/RESET and VDP regions are served inside md, and the
//      device port's select bits for them stay low; only the VDP waits (a full FIFO, or
//      a data-port read before its prefetch). The Z80's
//      window cycles take the 68000 bus with /BR, /BG and /BGACK; while md_zbus holds
//      it, md_cpu_map sees md_zbus's address and strobes instead of the 68000's, and
//      the bus monitor outputs show whichever master has the bus. md_vdp gives md_irq
//      the V- and H-interrupt requests and the three enables; the TH interrupt comes
//      from md_io and also strobes the VDP's HV latch. md_irq's acknowledge is a
//      one-clock pulse at the first bus state of each interrupt acknowledge cycle, with
//      the level on A3-A1. The Z80's /INT is the VDP's; /NMI is idle. /BERR is idle.
//
//      The VDP is the third bus master, for DMA. It goes before md_zbus when both ask
//      for the bus, and a Z80 window cycle waits until a transfer ends. Its reads are
//      not 68000 cycles (a transfer needs a word every 16 MCLK, a 68000 cycle takes
//      28): /AS stays high, and the address goes to md_cpu_map with a read level. To a
//      cartridge a DMA read is o_cart_rd high with the address for at least 8 MCLK,
//      until i_cart_ready, and low for at least 2 MCLK before the next; with
//      i_cart_ready tied high the data must be valid in those 8.
//
//      The expansion port is for an adapter in the cartridge slot (the 32X). With
//      i_exp_mem_en high it takes $800000-$9FFFFF, with i_exp_reg_en high
//      $A15100-$A153FF, from the 68000, the Z80's window and the VDP's DMA alike; with
//      both tied low the ranges read $FFFF as before. A read is o_exp_rd high with
//      o_exp_adr until i_exp_ready, as the cartridge port has it. A write is one
//      o_exp_wr pulse once i_exp_ready is high, with o_dev_be and o_dev_dat; the cycle
//      waits for it. The adapter sits between md and the cartridge, so the vector area
//      and $A130EC are its own to answer, on the cartridge and /TIME ports. o_bd marks
//      the pixels where the backdrop shows, for the adapter's mixer.
//
//      Resets: i_rst_n is the board reset; everything but the work RAM takes it, and
//      the work RAM keeps its contents.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     MASTER_HZ    = 53693175, // Master clock in Hz (NTSC)
    parameter logic [7:0] VERSION      = 8'hA0, // Version register: export, NTSC
    parameter integer     PAD_TIMEOUT  = 80540  // 6-button timeout in MCLK (1.5 ms)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, 53.693175 MHz (NTSC)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Clock enables                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce_68k,             // 68000 bus state, two per 7 MCLK
    output logic          o_ce_fm,              // YM2612 clock, MCLK / 7
    output logic          o_ce_z80,             // Z80 clock, MCLK / 15
    output logic          o_ce_psg,             // PSG clock, MCLK / 15
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cart_rd,            // Cartridge read cycle (level)
    output logic          o_cart_wr,            // Write pulse ($000000-$3FFFFF)
    output logic [21:1]   o_cart_adr,           // Cartridge word address
    input  wire  [15:0]   i_cart_dat,           // Cartridge data, valid by the end of S6
    input  wire           i_cart_ready,         // The read's word is ready
    //------------------------------------------//---------------------------------------
    // Devices of later gates                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 4:0]   o_dev_sel,            // One-hot {0, TIME, 0, 0, 0}
    output logic          o_dev_rd,             // Read pulse
    output logic          o_dev_wr,             // Write pulse
    output logic [15:1]   o_dev_adr,            // Word offset within the device
    output logic [ 1:0]   o_dev_be,             // Byte enables {even, odd}
    output logic [15:0]   o_dev_dat,            // Write data (also the cartridge's)
    input  wire           i_dev_ready,          // The selected device can finish
    input  wire  [15:0]   i_time_dat,           // /TIME read data
    //------------------------------------------//---------------------------------------
    // Expansion port (tie the enables low      // Descriptions
    // when there is no adapter)                //
    //------------------------------------------//---------------------------------------
    input  wire           i_exp_mem_en,         // The adapter takes $800000-$9FFFFF
    input  wire           i_exp_reg_en,         // The adapter takes $A15100-$A153FF
    output logic          o_exp_rd,             // Read (level)
    output logic          o_exp_wr,             // Write pulse (o_dev_be, o_dev_dat)
    output logic [23:1]   o_exp_adr,            // A23-A1, whatever the region
    input  wire  [15:0]   i_exp_dat,            // Read data
    input  wire           i_exp_ready,          // Read data valid, or write can be taken
    //------------------------------------------//---------------------------------------
    // Video and PSG writes                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Pixel clock enable
    output logic          o_hsync_n,            // Horizontal sync
    output logic          o_vsync_n,            // Vertical sync
    output logic          o_de,                 // Picture area
    output logic          o_h40,                // Line mode: 1 H40, 0 H32
    output logic [ 3:0]   o_r,                  // Pixel colour (0-14), valid while o_de
    output logic [ 3:0]   o_g,
    output logic [ 3:0]   o_b,
    output logic          o_bd,                 // The backdrop shows here
    output logic          o_psg_wr,             // PSG write pulse (monitor)
    output logic [ 7:0]   o_psg_dat,            // PSG write data
    //------------------------------------------//---------------------------------------
    // Sound                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_snd_tick,           // Pulse: a new sample, every 1,008 MCLK
    output logic signed [15:0] o_snd_l,         // Left, held between samples
    output logic signed [15:0] o_snd_r,         // Right
    //------------------------------------------//---------------------------------------
    // Controllers                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_pad1_type,          // Port 1: 0 none, 1 3-button, 2 6-button
    input  wire  [11:0]   i_pad1,               // {MODE,X,Y,Z,START,A,C,B,R,L,D,U}, high = pressed
    input  wire  [ 1:0]   i_pad2_type,          // Port 2: as port 1
    input  wire  [11:0]   i_pad2,               // Port 2 buttons
    input  wire  [ 2:0]   i_th,                 // TH driven by a device per port (1 = idle)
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
    output logic [ 3:0]   o_mon_region,         // md_cpu_map region code
    output logic [ 2:0]   o_mon_ipl_n,          // /IPL2-0 from md_irq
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
    // 68000 pins
    wire          w_cpu_as_n;                   // /AS
    wire          w_cpu_rd_wr_n;                // R/W
    wire          w_cpu_uds_n;                  // /UDS
    wire          w_cpu_lds_n;                  // /LDS
    wire  [23:1]  w_cpu_adr;                    // A23-A1
    wire  [ 2:0]  w_cpu_fc;                     // FC2-FC0
    wire          w_cpu_off;                    // o_bus_oe_n: the 68000 floats its bus
    wire          w_br_n;                       // /BR: either bus master's
    wire          w_z_br_n, w_z_bgack_n;        // /BR and /BGACK from md_zbus
    wire          w_bg_n;                       // /BG
    wire          w_bgack_n;                    // /BGACK: either bus master's
    // 68000 bus, from whichever master has it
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
    wire          w_ce_68k;                     // 68000 bus-state enable
    // Work RAM
    wire  [15:1]  w_wram_adr;                   // Word address
    wire          w_wram_wr;                    // Write pulse
    wire  [15:0]  w_wram_dat;                   // Registered read data
    wire  [ 1:0]  w_be;                         // Byte enables
    // Devices
    wire  [ 4:0]  w_dev_sel;                    // md_cpu_map's select, I/O included
    wire          w_dev_rd;                     // Read pulse
    wire          w_dev_wr;                     // Write pulse
    wire          w_io_sel;                     // The I/O region
    wire          w_int_sel;                    // A region served inside md
    // Z80 subsystem
    wire  [15:0]  w_z_adr;                      // Z80 A15-A0
    wire  [ 7:0]  w_z_wdat;                     // Z80 write data
    wire  [ 7:0]  w_z_rdat;                     // Z80 read data
    wire          w_z_mreq_n, w_z_rd_n, w_z_wr_n, w_z_rfsh_n, w_z_busak_n;
    wire          w_z_wait_n, w_z_busrq_n, w_z_rst_n;
    wire  [15:0]  w_z80_dat;                    // Z80-space read data (68000 side)
    wire  [15:0]  w_ctrl_dat;                   // BUSREQ/RESET read data
    wire          w_ym_wr;                      // YM2612 write pulse
    wire  [ 1:0]  w_ym_a;                       // YM2612 A1-A0
    wire  [ 7:0]  w_ym_wdat;                    // YM2612 write data
    wire  [ 7:0]  w_ym_rdat;                    // YM2612 status
    // Sound
    wire  signed [16:0] w_fm_l, w_fm_r;         // YM2612 output
    wire  [13:0]  w_psg;                        // PSG level
    // md_zbus as 68000 bus master
    wire          w_m_own, w_m_as_n, w_m_rd_wr_n, w_m_uds_n, w_m_lds_n, w_m_dat_oe;
    wire  [23:1]  w_m_adr;
    wire  [15:0]  w_m_dat;
    wire  [15:0]  w_io_dat;                     // md_io read data
    wire          w_ext_int;                    // TH interrupt pulse
    // VDP
    wire  [15:0]  w_vdp_dat;                    // Read data
    wire          w_vdp_ready;                  // The VDP cycle can finish
    wire          w_v_br_n, w_v_bgack_n;        // /BR and /BGACK from md_vdp
    wire          w_v_own;                      // md_vdp has the bus
    wire          w_dma_rd;                     // DMA read (level)
    wire  [23:1]  w_dma_adr;                    // DMA address
    wire          w_dma_ready;                  // DMA word ready
    wire  [15:0]  w_dma_dat;                    // DMA word
    wire          w_vint, w_hint;               // Interrupt requests
    wire  [ 2:0]  w_ie;                         // Enables {IE2, IE1 H, IE0 V}
    wire          w_vint_pend;                  // md_irq's V flag
    wire          w_z_int_n;                    // Z80 /INT
    // Interrupts
    wire  [ 2:0]  w_ipl_n;                      // /IPL2-0
    wire          w_iack;                       // Acknowledge pulse
    logic         r_iack_q;                     // Last bus state was an acknowledge

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign w_dat          = w_map_oe ? w_map_dat : 16'hzzzz;
    assign w_dat          = w_m_dat_oe ? w_m_dat : 16'hzzzz;
    assign w_br_n         = w_z_br_n && w_v_br_n;
    assign w_bgack_n      = w_z_bgack_n && w_v_bgack_n;
    assign w_as_n         = w_v_own ? 1'b1 : (w_m_own ? w_m_as_n : w_cpu_as_n);
    assign w_rd_wr_n      = w_m_own ? w_m_rd_wr_n : w_cpu_rd_wr_n;
    assign w_uds_n        = w_m_own ? w_m_uds_n   : w_cpu_uds_n;
    assign w_lds_n        = w_m_own ? w_m_lds_n   : w_cpu_lds_n;
    assign w_adr          = w_v_own ? w_dma_adr : (w_m_own ? w_m_adr : w_cpu_adr);
    assign w_fc           = w_m_own ? 3'b101      : w_cpu_fc;
    assign o_ce_68k       = w_ce_68k;
    assign o_dev_be       = w_be;
    assign o_exp_adr      = w_adr;
    assign w_io_sel       = w_dev_sel[1];
    assign w_int_sel      = w_dev_sel[4] || (|w_dev_sel[2:0]);
    assign o_dev_sel      = w_dev_sel & 5'b01000;
    assign o_dev_rd       = w_dev_rd && !w_int_sel;
    assign o_dev_wr       = w_dev_wr && !w_int_sel;
    assign w_iack         = w_ce_68k && (o_mon_region == 4'd9) && !r_iack_q;
    assign o_mon_ipl_n    = w_ipl_n;
    assign o_dev_dat      = w_dat;
    assign o_mon_as_n     = w_as_n;
    assign o_mon_rd_wr_n  = w_rd_wr_n;
    assign o_mon_uds_n    = w_uds_n;
    assign o_mon_lds_n    = w_lds_n;
    assign o_mon_adr      = w_adr;
    assign o_mon_fc       = w_fc;
    assign o_mon_dat      = w_dat;
    assign o_mon_dtack_n  = w_dtack_n;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    md_clkgen
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .MASTER_HZ          ( MASTER_HZ         )) // Master clock in Hz
    u_md_clkgen                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and enables                      // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .o_ce_68k           ( w_ce_68k          ), // [O][1]  Two per 7 MCLK
        .o_ce_fm            ( o_ce_fm           ), // [O][1]  MCLK / 7
        .o_ce_z80           ( o_ce_z80          ), // [O][1]  MCLK / 15
        .o_ce_psg           ( o_ce_psg          ), // [O][1]  MCLK / 15
        .o_phase7           (                   ), // [O][3]  Bench visibility only
        .o_phase15          (                   )); // [O][4]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    // The RESET instruction's output, E, /VMA and o_clk are unused (no M6800
    // peripheral; the RESET instruction does not reset the Z80 or the VDP here).
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 #(
        .HALT_INPUT         ( 0                 )  // Nothing else drives /HALT; tri1 is not built
    ) u_mot_68000
    (   //-----------------------------------------//------------------------------------
        // 68000 pins                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  /RESET
        .i_ce               ( w_ce_68k          ), // [I][1]  One bus state per enable
        .o_rst_n            (                   ), // [O][1]  RESET instruction
        .o_as_n             ( w_cpu_as_n        ), // [O][1]  /AS
        .o_rd_wr_n          ( w_cpu_rd_wr_n     ), // [O][1]  R/W
        .o_uds_n            ( w_cpu_uds_n       ), // [O][1]  /UDS
        .o_lds_n            ( w_cpu_lds_n       ), // [O][1]  /LDS
        .i_dtack_n          ( w_dtack_n         ), // [I][1]  /DTACK
        .o_adr              ( w_cpu_adr         ), // [O][23] A23-A1
        .t_dat              ( w_dat             ), // [IO][16] D15-D0
        .o_fc               ( w_cpu_fc          ), // [O][3]  FC2-FC0
        .i_ipl_n            ( w_ipl_n           ), // [I][3]  /IPL2-0 from md_irq
        .i_berr_n           ( 1'b1              ), // [I][1]  Every cycle gets /DTACK
        .t_halt_n           ( w_halt_n          ), // [IO][1] /HALT
        .i_br_n             ( w_br_n            ), // [I][1]  /BR: Z80 window, VDP DMA
        .o_bg_n             ( w_bg_n            ), // [O][1]  /BG
        .i_bgack_n          ( w_bgack_n         ), // [I][1]  /BGACK
        .o_e                (                   ), // [O][1]  E
        .o_vma_n            (                   ), // [O][1]  /VMA
        .i_vpa_n            ( w_vpa_n           ), // [I][1]  Autovector on IACK
        .o_clk              (                   ), // [O][1]  CPU clock
        .o_bus_oe_n         ( w_cpu_off         ),  // [O][1]  High: bus floated
        .o_adr_oe_n         (                   ), // [O][1]  Address pad float control
        .o_halted           ( o_halted          )); // [O][1]  Double bus fault (not from w_halt_n: no tri1 in an FPGA)
    /* verilator lint_on PINCONNECTEMPTY */

    md_cpu_map u_md_cpu_map                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_ce               ( w_ce_68k          ), // [I][1]  68000 bus-state enable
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
        .o_region           ( o_mon_region      ), // [O][4]  Region code
        .i_dma_rd           ( w_dma_rd          ), // [I][1]  DMA read
        .o_dma_ready        ( w_dma_ready       ), // [O][1]  DMA word ready
        .o_dma_dat          ( w_dma_dat         ), // [O][16] DMA word
        //-----------------------------------------//------------------------------------
        // Cartridge and work RAM                  //
        //-----------------------------------------//------------------------------------
        .o_cart_rd          ( o_cart_rd         ), // [O][1]  Cartridge read
        .o_cart_wr          ( o_cart_wr         ), // [O][1]  Cartridge write pulse
        .o_cart_adr         ( o_cart_adr        ), // [O][21] Cartridge word address
        .i_cart_dat         ( i_cart_dat        ), // [I][16] Cartridge data
        .i_cart_ready       ( i_cart_ready      ), // [I][1]  Cartridge ready
        .o_wram_adr         ( w_wram_adr        ), // [O][15] Work RAM word address
        .o_wram_wr          ( w_wram_wr         ), // [O][1]  Work RAM write pulse
        .i_wram_dat         ( w_wram_dat        ), // [I][16] Work RAM data
        //-----------------------------------------//------------------------------------
        // Devices                                 //
        //-----------------------------------------//------------------------------------
        .o_dev_sel          ( w_dev_sel         ), // [O][5]  Device select
        .o_dev_rd           ( w_dev_rd          ), // [O][1]  Read pulse
        .o_dev_wr           ( w_dev_wr          ), // [O][1]  Write pulse
        .o_dev_adr          ( o_dev_adr         ), // [O][15] Device offset
        .o_be               ( w_be              ), // [O][2]  Byte enables
        .i_dev_ready        ( w_dev_sel[4] ? w_vdp_ready : (w_int_sel || i_dev_ready) ), // [I][1]
        .i_z80_dat          ( w_z80_dat         ), // [I][16] Z80 space data
        .i_io_dat           ( w_io_dat          ), // [I][16] I/O data
        .i_ctrl_dat         ( w_ctrl_dat        ), // [I][16] BUSREQ/RESET data
        .i_time_dat         ( i_time_dat        ), // [I][16] /TIME data
        .i_vdp_dat          ( w_vdp_dat         ), // [I][16] VDP data
        //-----------------------------------------//------------------------------------
        // Expansion port                          //
        //-----------------------------------------//------------------------------------
        .i_exp_mem_en       ( i_exp_mem_en      ), // [I][1]  Takes $800000-$9FFFFF
        .i_exp_reg_en       ( i_exp_reg_en      ), // [I][1]  Takes $A15100-$A153FF
        .o_exp_rd           ( o_exp_rd          ), // [O][1]  Read
        .o_exp_wr           ( o_exp_wr          ), // [O][1]  Write pulse
        .i_exp_dat          ( i_exp_dat         ), // [I][16] Read data
        .i_exp_ready        ( i_exp_ready       )); // [I][1]  Ready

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

    md_io
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .VERSION            ( VERSION           ), // Version register
        .TIMEOUT_MCLK       ( PAD_TIMEOUT       )) // 6-button timeout
    u_md_io                                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_wr               ( w_dev_wr && w_io_sel ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[4:1]    ), // [I][4]  Register, A4-A1
        .i_be               ( w_be              ), // [I][2]  Byte enables
        .i_dat              ( w_dat             ), // [I][16] Data bus
        .o_dat              ( w_io_dat          ), // [O][16] Read data
        .i_pad1_type        ( i_pad1_type       ), // [I][2]  Port 1 controller
        .i_pad1             ( i_pad1            ), // [I][12] Port 1 buttons
        .i_pad2_type        ( i_pad2_type       ), // [I][2]  Port 2 controller
        .i_pad2             ( i_pad2            ), // [I][12] Port 2 buttons
        .i_th               ( i_th              ), // [I][3]  TH from devices
        .o_ext_int          ( w_ext_int         )); // [O][1]  TH interrupt

    /* verilator lint_off PINCONNECTEMPTY */
    md_irq u_md_irq                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_vint             ( w_vint            ), // [I][1]  V-interrupt request
        .i_hint             ( w_hint            ), // [I][1]  H-interrupt request
        .i_ext              ( w_ext_int         ), // [I][1]  TH interrupt
        .i_ie0              ( w_ie[0]           ), // [I][1]  V enable
        .i_ie1              ( w_ie[1]           ), // [I][1]  H enable
        .i_ie2              ( w_ie[2]           ), // [I][1]  External enable
        .i_iack             ( w_iack            ), // [I][1]  Acknowledge pulse
        .i_iack_level       ( w_adr[3:1]        ), // [I][3]  Level acknowledged
        .o_ipl_n            ( w_ipl_n           ), // [O][3]  /IPL2-0
        .o_vint_pend        ( w_vint_pend       ), // [O][1]  VDP status F
        .o_hint_pend        (                   ), // [O][1]  Bench visibility only
        .o_ext_pend         (                   )); // [O][1]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    // The Z80 at MCLK/15. /INT is the VDP's V-interrupt; /NMI is idle.
    /* verilator lint_off PINCONNECTEMPTY */
    z80 u_z80                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Z80 pins                                // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_z_rst_n         ), // [I][1]  RESET register and board
        .i_ce               ( o_ce_z80          ), // [I][1]  MCLK / 15
        .i_wait_n           ( w_z_wait_n        ), // [I][1]  md_zbus: window cycles
        .i_int_n            ( w_z_int_n         ), // [I][1]  VDP V-interrupt
        .i_nmi_n            ( 1'b1              ), // [I][1]  Not connected
        .i_busrq_n          ( w_z_busrq_n       ), // [I][1]  BUSREQ register
        .i_dat              ( w_z_rdat          ), // [I][8]  Read data
        .o_dat              ( w_z_wdat          ), // [O][8]  Write data
        .o_adr              ( w_z_adr           ), // [O][16] A15-A0
        .o_m1_n             (                   ), // [O][1]  /M1
        .o_mreq_n           ( w_z_mreq_n        ), // [O][1]  /MREQ
        .o_iorq_n           (                   ), // [O][1]  /IORQ (no I/O devices)
        .o_rd_n             ( w_z_rd_n          ), // [O][1]  /RD
        .o_wr_n             ( w_z_wr_n          ), // [O][1]  /WR
        .o_rfsh_n           ( w_z_rfsh_n        ), // [O][1]  /RFSH
        .o_halt_n           (                   ), // [O][1]  /HALT
        .o_busak_n          ( w_z_busak_n       )); // [O][1]  /BUSAK
    /* verilator lint_on PINCONNECTEMPTY */

    /* verilator lint_off PINCONNECTEMPTY */
    md_zbus u_md_zbus                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Board reset
        .i_ce_68k           ( w_ce_68k          ), // [I][1]  68000 bus-state enable
        //-----------------------------------------//------------------------------------
        // Z80 bus                                 //
        //-----------------------------------------//------------------------------------
        .i_z_adr            ( w_z_adr           ), // [I][16] A15-A0
        .i_z_dat            ( w_z_wdat          ), // [I][8]  Write data
        .i_z_mreq_n         ( w_z_mreq_n        ), // [I][1]  /MREQ
        .i_z_rd_n           ( w_z_rd_n          ), // [I][1]  /RD
        .i_z_wr_n           ( w_z_wr_n          ), // [I][1]  /WR
        .i_z_rfsh_n         ( w_z_rfsh_n        ), // [I][1]  /RFSH
        .i_z_busak_n        ( w_z_busak_n       ), // [I][1]  /BUSAK
        .o_z_dat            ( w_z_rdat          ), // [O][8]  Read data
        .o_z_wait_n         ( w_z_wait_n        ), // [O][1]  /WAIT
        .o_z_busrq_n        ( w_z_busrq_n       ), // [O][1]  /BUSRQ
        .o_z_rst_n          ( w_z_rst_n         ), // [O][1]  Z80 and YM2612 reset
        //-----------------------------------------//------------------------------------
        // YM2612                                  //
        //-----------------------------------------//------------------------------------
        .o_ym_wr            ( w_ym_wr           ), // [O][1]  Write pulse
        .o_ym_a             ( w_ym_a            ), // [O][2]  A1-A0
        .o_ym_dat           ( w_ym_wdat         ), // [O][8]  Write data
        .i_ym_dat           ( w_ym_rdat         ), // [I][8]  Status
        //-----------------------------------------//------------------------------------
        // 68000 side                              //
        //-----------------------------------------//------------------------------------
        .i_sel_z80          ( w_dev_sel[0]      ), // [I][1]  Z80 space
        .i_sel_ctrl         ( w_dev_sel[2]      ), // [I][1]  BUSREQ/RESET
        .i_wr               ( w_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr         ), // [I][15] Offset
        .i_be               ( w_be              ), // [I][2]  Byte enables
        .i_dat              ( w_dat             ), // [I][16] Data bus
        .o_z80_dat          ( w_z80_dat         ), // [O][16] Z80-space read data
        .o_ctrl_dat         ( w_ctrl_dat        ), // [O][16] BUSREQ/RESET read data
        //-----------------------------------------//------------------------------------
        // 68000 bus master                        //
        //-----------------------------------------//------------------------------------
        .o_br_n             ( w_z_br_n          ), // [O][1]  /BR
        .i_bg_n             ( w_bg_n || !w_v_br_n || w_v_own ), // [I][1] /BG, after DMA
        .i_cpu_off          ( w_cpu_off         ), // [I][1]  68000 bus floated
        .i_cpu_as_n         ( w_cpu_as_n        ), // [I][1]  68000 /AS
        .o_bgack_n          ( w_z_bgack_n       ), // [O][1]  /BGACK
        .o_m_own            ( w_m_own           ), // [O][1]  md_zbus has the bus
        .o_m_as_n           ( w_m_as_n          ), // [O][1]  /AS
        .o_m_rd_wr_n        ( w_m_rd_wr_n       ), // [O][1]  R/W
        .o_m_uds_n          ( w_m_uds_n         ), // [O][1]  /UDS
        .o_m_lds_n          ( w_m_lds_n         ), // [O][1]  /LDS
        .o_m_adr            ( w_m_adr           ), // [O][23] A23-A1
        .o_m_dat            ( w_m_dat           ), // [O][16] Write data
        .o_m_dat_oe         ( w_m_dat_oe        ), // [O][1]  Drive the data bus
        .i_m_dtack_n        ( w_dtack_n         ), // [I][1]  /DTACK
        .i_m_dat            ( w_dat             ), // [I][16] Data bus
        //-----------------------------------------//------------------------------------
        // Status                                  //
        //-----------------------------------------//------------------------------------
        .o_bank             (                   ), // [O][9]  Bench visibility only
        .o_busreq           (                   ), // [O][1]  Bench visibility only
        .o_granted          (                   )); // [O][1]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    /* verilator lint_off PINCONNECTEMPTY */
    md_ym2612 u_md_ym2612                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( w_z_rst_n         ), // [I][1]  The Z80's reset line
        .i_ce               ( o_ce_fm           ), // [I][1]  MCLK / 7
        .i_wr               ( w_ym_wr           ), // [I][1]  Write pulse
        .i_a                ( w_ym_a            ), // [I][2]  A1-A0
        .i_dat              ( w_ym_wdat         ), // [I][8]  Write data
        .o_dat              ( w_ym_rdat         ), // [O][8]  Status
        .o_flags            (                   ), // [O][2]  Bench visibility only
        .o_tick             (                   ), // [O][1]  Bench visibility only
        .o_l                ( w_fm_l            ), // [O][17] Left
        .o_r                ( w_fm_r            )); // [O][17] Right
    /* verilator lint_on PINCONNECTEMPTY */

    // The PSG is part of the VDP and takes the board reset, not the Z80's.
    md_psg u_md_psg                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_ce               ( o_ce_psg          ), // [I][1]  MCLK / 15
        .i_wr               ( o_psg_wr          ), // [I][1]  Write pulse from md_vdp
        .i_dat              ( o_psg_dat         ), // [I][8]  Write data
        .o_level            ( w_psg             )); // [O][14] Level

    md_snd_mix u_md_snd_mix                        //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_fm_l             ( w_fm_l            ), // [I][17] YM2612 left
        .i_fm_r             ( w_fm_r            ), // [I][17] YM2612 right
        .i_psg              ( w_psg             ), // [I][14] PSG level
        .o_tick             ( o_snd_tick        ), // [O][1]  New sample
        .o_l                ( o_snd_l           ), // [O][16] Left
        .o_r                ( o_snd_r           )); // [O][16] Right

    /* verilator lint_off PINCONNECTEMPTY */
    md_vdp u_md_vdp                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_sel              ( w_dev_sel[4]      ), // [I][1]  VDP region cycle
        .i_rd_wr_n          ( w_rd_wr_n         ), // [I][1]  R/W
        .i_rd               ( w_dev_rd          ), // [I][1]  Read pulse
        .i_wr               ( w_dev_wr          ), // [I][1]  Write pulse
        .i_adr              ( o_dev_adr[4:1]    ), // [I][4]  A4-A1
        .i_be               ( w_be              ), // [I][2]  Byte enables
        .i_dat              ( w_dat             ), // [I][16] Data bus
        .o_dat              ( w_vdp_dat         ), // [O][16] Read data
        .o_ready            ( w_vdp_ready       ), // [O][1]  Cycle can finish
        .i_ce_68k           ( w_ce_68k          ), // [I][1]  68000 bus-state enable
        .o_br_n             ( w_v_br_n          ), // [O][1]  /BR
        .i_hold_ok          ( !w_bg_n || w_m_own ), // [I][1] No 68000 cycle follows
        .i_granted          ( !w_bg_n && w_cpu_off && w_cpu_as_n && !w_m_own ), // [I][1]
        .o_bgack_n          ( w_v_bgack_n       ), // [O][1]  /BGACK
        .o_dma_own          ( w_v_own           ), // [O][1]  md_vdp has the bus
        .o_dma_rd           ( w_dma_rd          ), // [O][1]  DMA read
        .o_dma_adr          ( w_dma_adr         ), // [O][23] DMA address
        .i_dma_ready        ( w_dma_ready       ), // [I][1]  DMA word ready
        .i_dma_dat          ( w_dma_dat         ), // [I][16] DMA word
        .o_vint             ( w_vint            ), // [O][1]  V-interrupt request
        .o_hint             ( w_hint            ), // [O][1]  H-interrupt request
        .o_ie               ( w_ie              ), // [O][3]  Enables
        .i_vint_pend        ( w_vint_pend       ), // [I][1]  Status F
        .i_hl               ( w_ext_int         ), // [I][1]  HV latch strobe
        .o_z80_int_n        ( w_z_int_n         ), // [O][1]  Z80 /INT
        .o_psg_wr           ( o_psg_wr          ), // [O][1]  PSG write pulse
        .o_psg_dat          ( o_psg_dat         ), // [O][8]  PSG write data
        .o_pix_ce           ( o_pix_ce          ), // [O][1]  Pixel clock enable
        .o_hsync_n          ( o_hsync_n         ), // [O][1]  HSYNC
        .o_vsync_n          ( o_vsync_n         ), // [O][1]  VSYNC
        .o_de               ( o_de              ), // [O][1]  Picture area
        .o_h40              ( o_h40             ), // [O][1]  Line mode
        .o_r                ( o_r               ), // [O][4]  Red
        .o_g                ( o_g               ), // [O][4]  Green
        .o_b                ( o_b               ), // [O][4]  Blue
        .o_bd               ( o_bd              ), // [O][1]  The backdrop shows
        .o_hcnt             (                   ), // [O][9]  Bench visibility only
        .o_vcnt             (                   ), // [O][9]  Bench visibility only
        .o_slot             (                   ), // [O][1]  Bench visibility only
        .o_slot_ext         (                   )); // [O][1]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    always_ff @(posedge i_clk) begin : IACK_EDGE
        if (!i_rst_n)
            r_iack_q <= 1'b0;
        else if (w_ce_68k)
            r_iack_q <= (o_mon_region == 4'd9);
    end : IACK_EDGE

endmodule : md
`default_nettype wire
