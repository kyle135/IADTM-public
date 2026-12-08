//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tang_sdram.sv
//  Module:      tang_sdram
//  Target:      Sipeed TANG SDRAM V1.1 module (64 MB, 2x20 header P1)
//
//  Description:
//      Module-level wrapper for the Sipeed TANG SDRAM V1.1. It instantiates the shared
//      sdram_512m16_controller (iadtm_ip/units/peripheral/sdram) and names the SDRAM
//      side after the module's P1 nets, so a board top connects one port per header pin
//      (see doc/tang_sdram_pinout.md).
//
//      The module carries two 256 Mbit x16 dies on one DQ bus, one CS (P1.33 CS0) and no
//      CKE pin (CKE is tied high on the module). The controller addresses it as one
//      512 Mbit x16 part: column bit A9 selects the die. The controller's o_sd_cke is
//      therefore left unconnected here.
//
//      Command side: the controller's valid/ready command interface, unchanged.
//        i_cmd_addr is a halfword address {bank, row, col} = addr[24:23], addr[22:10],
//        addr[9:0] (32M halfwords = 64 MB). BURST_LEN, READ_BURSTS and the burst ports
//        behave as described in the sdram_256m16_controller header.
//
//      Clock: o_sdram_clk is the controller clock inverted (see the controller header).
//        Above about 50 MHz forward a phase-shifted PLL clock or a DDR output register
//        instead, and constrain it.
//
//      Not compatible with the MiSTer SDRAM V3.0 board, despite the same 2x20 footprint:
//        on the MiSTer board P1.29 is not connected and P1.30 is GND, while on the TANG
//        module they are LDQM and UDQM. Driving o_sdram_udm high into a MiSTer board
//        shorts an FPGA output to ground (doc/media/tang_sdram_vs_mister_sdram.jpg).
//
//  Verification status: hvl/tang_sdram_tb.sv against the GX150 board's behavioral
//      SDRAM (make verilator_all). Not yet run on hardware (BUG-023).
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module tang_sdram #(
    //---------------------------------//------------------------------------------------
    // Parameter                       // Description
    //---------------------------------//------------------------------------------------
    parameter int unsigned CLK_HZ      = 50_000_000, // controller clock [Hz], integer MHz
    parameter int unsigned CAS_LAT     = 2,          // CAS latency, 2 or 3
    parameter int unsigned BURST_LEN   = 1,          // beats per access: 1, 2, 4 or 8
    parameter int unsigned READ_BURSTS = 1,          // bursts one read may chain: 1, 2 or 4
    parameter int unsigned LEN_BITS    = (BURST_LEN * READ_BURSTS > 1) ? $clog2(BURST_LEN * READ_BURSTS) : 1
) (
    //---------------------------------//------------------------------------------------
    // Clock and reset                 // Description
    //---------------------------------//------------------------------------------------
    input  wire                 i_clk,          // controller clock
    input  wire                 i_rst_n,        // synchronous reset, active-low

    //---------------------------------//------------------------------------------------
    // Command interface               // Description
    //---------------------------------//------------------------------------------------
    input  wire                 i_cmd_valid,    // command request strobe
    input  wire                 i_cmd_write,    // 1 = write, 0 = read
    input  wire [24:0]          i_cmd_addr,     // halfword address {bank,row,col}
    input  wire [15:0]          i_cmd_wdata,    // write data (beat o_wr_beat)
    input  wire [ 1:0]          i_cmd_wstrb,    // byte write-enables, every beat
    input  wire [LEN_BITS-1:0]  i_cmd_len,      // beats with data - 1
    output wire                 o_cmd_ready,    // can accept a command this cycle
    output wire [LEN_BITS-1:0]  o_wr_beat,      // write beat taken from i_cmd_wdata

    //---------------------------------//------------------------------------------------
    // Response interface              // Description
    //---------------------------------//------------------------------------------------
    output wire                 o_rsp_valid,    // command complete (1-cycle pulse)
    output wire [15:0]          o_rsp_rdata,    // read data (beat 0)
    output wire                 o_rd_valid,     // read beat valid
    output wire [LEN_BITS-1:0]  o_rd_beat,      // index of that beat
    output wire [15:0]          o_rd_data,      // data of that beat
    output wire                 o_init_done,    // JEDEC init complete
    output wire                 o_busy,         // a command is in flight

    //---------------------------------//------------------------------------------------
    // TANG SDRAM V1.1 header P1       // P1 pin(s)
    //---------------------------------//------------------------------------------------
    output wire                 o_sdram_clk,    // 20
    output wire                 o_sdram_cs0_n,  // 33
    output wire                 o_sdram_ras_n,  // 32
    output wire                 o_sdram_cas_n,  // 31
    output wire                 o_sdram_we_n,   // 27
    output wire                 o_sdram_ldm,    // 29  DQ[7:0] mask
    output wire                 o_sdram_udm,    // 30  DQ[15:8] mask
    output wire [ 1:0]          o_sdram_ba,     // 34, 35
    output wire [12:0]          o_sdram_a,      // see doc/tang_sdram_pinout.md
    inout  wire [15:0]          io_sdram_d      // see doc/tang_sdram_pinout.md
);

    // The module ties CKE high; the controller's CKE output has nowhere to go.
    wire w_cke_unused;

    sdram_512m16_controller #(
        .CLK_HZ      ( CLK_HZ        ),
        .CAS_LAT     ( CAS_LAT       ),
        .BURST_LEN   ( BURST_LEN     ),
        .READ_BURSTS ( READ_BURSTS   ),
        .LEN_BITS    ( LEN_BITS      )
    ) u_ctrl (
        .i_clk       ( i_clk         ),
        .i_rst_n     ( i_rst_n       ),
        .i_cmd_valid ( i_cmd_valid   ),
        .i_cmd_write ( i_cmd_write   ),
        .i_cmd_addr  ( i_cmd_addr    ),
        .i_cmd_wdata ( i_cmd_wdata   ),
        .i_cmd_wstrb ( i_cmd_wstrb   ),
        .i_cmd_len   ( i_cmd_len     ),
        .o_cmd_ready ( o_cmd_ready   ),
        .o_wr_beat   ( o_wr_beat     ),
        .o_rsp_valid ( o_rsp_valid   ),
        .o_rsp_rdata ( o_rsp_rdata   ),
        .o_rd_valid  ( o_rd_valid    ),
        .o_rd_beat   ( o_rd_beat     ),
        .o_rd_data   ( o_rd_data     ),
        .o_init_done ( o_init_done   ),
        .o_busy      ( o_busy        ),
        .o_sd_clk    ( o_sdram_clk   ),
        .o_sd_cke    ( w_cke_unused  ),
        .o_sd_cs_n   ( o_sdram_cs0_n ),
        .o_sd_ras_n  ( o_sdram_ras_n ),
        .o_sd_cas_n  ( o_sdram_cas_n ),
        .o_sd_we_n   ( o_sdram_we_n  ),
        .o_sd_ldqm   ( o_sdram_ldm   ),
        .o_sd_udqm   ( o_sdram_udm   ),
        .o_sd_bs     ( o_sdram_ba    ),
        .o_sd_a      ( o_sdram_a     ),
        .t_sd_dq     ( io_sdram_d    )
    );

endmodule
`default_nettype wire
