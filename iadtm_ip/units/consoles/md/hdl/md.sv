//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md.sv
//  Module:      md
//  Description:
//      Mega Drive / Genesis system board (Gates 1-2): md_clkgen's enables, the
//      mot_68000 at MCLK/7 on its clock enable, md_cpu_map's decode and /DTACK, the
//      64 KiB work RAM, md_io (version register and controller ports) and md_irq (the
//      interrupt encoder). The cartridge is a synchronous read port with a ready input,
//      and the devices of later gates (Z80 space, BUSREQ/RESET, /TIME, VDP) are ports a
//      bench stands in for. The 68000 boots from the cartridge: there is no BIOS and
//      no TMSS, as on an early model 1.
//
//      The I/O region is served inside md: it never waits, and the device port's
//      select bit for it (bit 1) stays low. Until the VDP (Gate 4), the V- and
//      H-interrupt requests and the three interrupt enables are ports; the TH
//      interrupt comes from md_io. md_irq's acknowledge is a one-clock pulse at the
//      first bus state of each interrupt acknowledge cycle, with the level on A3-A1.
//      /BERR and bus arbitration are idle (Gate 3 adds the Z80's use of the 68000 bus,
//      Gate 7 the VDP's DMA).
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
    output logic [ 4:0]   o_dev_sel,            // One-hot {VDP, TIME, CTRL, 0, Z80}
    output logic          o_dev_rd,             // Read pulse
    output logic          o_dev_wr,             // Write pulse
    output logic [15:1]   o_dev_adr,            // Word offset within the device
    output logic [ 1:0]   o_dev_be,             // Byte enables {even, odd}
    output logic [15:0]   o_dev_dat,            // Write data (also the cartridge's)
    input  wire           i_dev_ready,          // The selected device can finish
    input  wire  [15:0]   i_z80_dat,            // Z80 space read data
    input  wire  [15:0]   i_ctrl_dat,           // BUSREQ/RESET read data
    input  wire  [15:0]   i_time_dat,           // /TIME read data
    input  wire  [15:0]   i_vdp_dat,            // VDP read data
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vint,               // V-interrupt request (pulse; VDP stand-in)
    input  wire           i_hint,               // H-interrupt request (pulse; VDP stand-in)
    input  wire  [ 2:0]   i_ie,                 // Enables {IE2 ext, IE1 H, IE0 V} (stand-in)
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
    wire  [15:0]  w_io_dat;                     // md_io read data
    wire          w_ext_int;                    // TH interrupt pulse
    // Interrupts
    wire  [ 2:0]  w_ipl_n;                      // /IPL2-0
    wire          w_iack;                       // Acknowledge pulse
    logic         r_iack_q;                     // Last bus state was an acknowledge

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign w_dat          = w_map_oe ? w_map_dat : 16'hzzzz;
    assign o_ce_68k       = w_ce_68k;
    assign o_dev_be       = w_be;
    assign w_io_sel       = w_dev_sel[1];
    assign o_dev_sel      = w_dev_sel & 5'b11101;
    assign o_dev_rd       = w_dev_rd && !w_io_sel;
    assign o_dev_wr       = w_dev_wr && !w_io_sel;
    assign w_iack         = w_ce_68k && (o_mon_region == 4'd9) && !r_iack_q;
    assign o_mon_ipl_n    = w_ipl_n;
    assign o_dev_dat      = w_dat;
    assign o_halted       = !w_halt_n;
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

    // The RESET instruction's output, /BG, E, /VMA, o_clk and o_bus_oe_n are unused until
    // later gates (no other bus master yet, and no M6800 peripheral).
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 u_mot_68000                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // 68000 pins                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  /RESET
        .i_ce               ( w_ce_68k          ), // [I][1]  One bus state per enable
        .o_rst_n            (                   ), // [O][1]  RESET instruction
        .o_as_n             ( w_as_n            ), // [O][1]  /AS
        .o_rd_wr_n          ( w_rd_wr_n         ), // [O][1]  R/W
        .o_uds_n            ( w_uds_n           ), // [O][1]  /UDS
        .o_lds_n            ( w_lds_n           ), // [O][1]  /LDS
        .i_dtack_n          ( w_dtack_n         ), // [I][1]  /DTACK
        .o_adr              ( w_adr             ), // [O][23] A23-A1
        .t_dat              ( w_dat             ), // [IO][16] D15-D0
        .o_fc               ( w_fc              ), // [O][3]  FC2-FC0
        .i_ipl_n            ( w_ipl_n           ), // [I][3]  /IPL2-0 from md_irq
        .i_berr_n           ( 1'b1              ), // [I][1]  Every cycle gets /DTACK
        .t_halt_n           ( w_halt_n          ), // [IO][1] /HALT
        .i_br_n             ( 1'b1              ), // [I][1]  No other bus master
        .o_bg_n             (                   ), // [O][1]  /BG
        .i_bgack_n          ( 1'b1              ), // [I][1]  /BGACK
        .o_e                (                   ), // [O][1]  E
        .o_vma_n            (                   ), // [O][1]  /VMA
        .i_vpa_n            ( w_vpa_n           ), // [I][1]  Autovector on IACK
        .o_clk              (                   ), // [O][1]  CPU clock
        .o_bus_oe_n         (                   )); // [O][1]  Pad float control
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
        .i_dev_ready        ( w_io_sel || i_dev_ready ), // [I][1]  I/O never waits
        .i_z80_dat          ( i_z80_dat         ), // [I][16] Z80 space data
        .i_io_dat           ( w_io_dat          ), // [I][16] I/O data
        .i_ctrl_dat         ( i_ctrl_dat        ), // [I][16] BUSREQ/RESET data
        .i_time_dat         ( i_time_dat        ), // [I][16] /TIME data
        .i_vdp_dat          ( i_vdp_dat         )); // [I][16] VDP data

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
        .i_vint             ( i_vint            ), // [I][1]  V-interrupt request
        .i_hint             ( i_hint            ), // [I][1]  H-interrupt request
        .i_ext              ( w_ext_int         ), // [I][1]  TH interrupt
        .i_ie0              ( i_ie[0]           ), // [I][1]  V enable
        .i_ie1              ( i_ie[1]           ), // [I][1]  H enable
        .i_ie2              ( i_ie[2]           ), // [I][1]  External enable
        .i_iack             ( w_iack            ), // [I][1]  Acknowledge pulse
        .i_iack_level       ( w_adr[3:1]        ), // [I][3]  Level acknowledged
        .o_ipl_n            ( w_ipl_n           ), // [O][3]  /IPL2-0
        .o_vint_pend        (                   ), // [O][1]  For the VDP status (Gate 4)
        .o_hint_pend        (                   ), // [O][1]  Bench visibility only
        .o_ext_pend         (                   )); // [O][1]  Bench visibility only
    /* verilator lint_on PINCONNECTEMPTY */

    always_ff @(posedge i_clk) begin : IACK_EDGE
        if (!i_rst_n)
            r_iack_q <= 1'b0;
        else if (w_ce_68k)
            r_iack_q <= (o_mon_region == 4'd9);
    end : IACK_EDGE

endmodule : md
`default_nettype wire
