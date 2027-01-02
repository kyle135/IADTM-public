//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_ram.sv
//  Module:      greek_ram
//  Description:
//      The work RAM, on chip: 32 bits for the SH-2 and 64 bits for the sprite engine, which reads
//      its list and its textures here. It stands where DDR will be later.
//
//      Byte order: a 32-bit word is the same word on both sides. The word at the lower address is
//      the lower half of the engine's 64 bits, as AXI has it. So a program writes descriptors and
//      textures as 32-bit words, just as the engine's specification draws them. A byte that the
//      SH-2, which is big-endian, writes at address 0 is bits 31:24 of the word.
//
//      The engine's port is an AXI read slave: INCR bursts of 8 bytes a beat, one after the other.
//      Its data has a register after the block RAMs, whose outputs are slow.
//      A burst that begins outside the RAM comes back with DECERR.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module greek_ram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          KB   = 128,          // Size in KB, a power of two
    parameter logic [31:0] BASE = 32'h0300_0000, // Its address
    parameter int          AW   = $clog2(KB) + 10 // Bits of a byte address (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SH-2                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_ena,               // Read or write in this clock
    input  wire            i_pair,              // Read the other word of the 8 bytes as well
    input  wire            i_we,                // Write
    input  wire  [AW-1:2]  i_adr,               // Word
    input  wire  [3:0]     i_be,                // Bit 3: bits 31:24
    input  wire  [31:0]    i_wdat,
    output logic [31:0]    o_rdat,              // From the next clock on, until the next i_ena
    output logic [31:0]    o_rdat_mate,         // The other word, with i_pair
    //------------------------------------------//---------------------------------------
    // Sprite engine, AXI read                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_araddr,
    input  wire  [3:0]     i_arlen,             // Beats less one
    input  wire            i_arvalid,
    output logic           o_arready,
    output logic [63:0]    o_rdata,
    output logic [1:0]     o_rresp,
    output logic           o_rlast,
    output logic           o_rvalid,
    input  wire            i_rready
);
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic            r_busy;                    // Beats are still to be read
    logic [AW-1:3]   r_adr;                     // The next one
    logic [3:0]      r_left;                    // and how many come after it
    logic            r_error;                   // The burst isn't in the RAM
    logic            r_read;                    // A beat is at the block RAMs' outputs
    logic            r_last;                    // and is the last
    logic            r_bad;                     // and has an error
    logic            r_odd;                     // The SH-2's word is in the upper bank
    wire             w_out  = !o_rvalid || i_rready;    // The output register is free
    wire             w_step = !r_read || w_out;         // and the block RAMs' outputs
    wire  [63:0]     w_beat;
    wire  [31:0]     w_cpu [0:1];
    wire             w_unused = &{1'b0, i_araddr[2:0]};

    assign o_arready = !r_busy;
    assign o_rdat    = w_cpu[r_odd];
    assign o_rdat_mate = w_cpu[!r_odd];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BURST
        if (!i_rst_n) begin
            r_busy   <= 1'b0;
            r_read   <= 1'b0;
            o_rvalid <= 1'b0;
        end
        else begin
            if (w_step) r_read   <= r_busy;
            if (w_out)  o_rvalid <= r_read;
            if (r_busy && w_step && (r_left == 4'd0)) r_busy <= 1'b0;
            if (i_arvalid && o_arready) r_busy <= 1'b1;
        end
        if (i_arvalid && o_arready) begin
            r_adr   <= i_araddr[AW-1:3];
            r_left  <= i_arlen;
            r_error <= (i_araddr[31:AW] != BASE[31:AW]);
        end
        else if (r_busy && w_step) begin
            r_adr  <= r_adr + 1'b1;
            r_left <= r_left - 4'd1;
        end
        if (r_busy && w_step) begin
            r_last <= (r_left == 4'd0);
            r_bad  <= r_error;
        end
        if (w_out) begin
            o_rdata <= w_beat;
            o_rlast <= r_last;
            o_rresp <= r_bad ? 2'b11 : 2'b00;
        end
        if (i_ena) r_odd <= i_adr[2];
    end : BURST

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    genvar gb;
    generate
        for (gb = 0; gb < 2; gb = gb + 1) begin : gen_bank
            true_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D          ( 32                ), // A word
                .N          ( 1 << (AW - 3)     ), // Half of the RAM's
                .A          ( AW - 3            )) // Address bits
            u_bank                                 //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_aclk     ( i_clk             ), // [I][1]    The SH-2's port
                .i_arst_n   ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
                .i_aadr     ( i_adr[AW-1:3]     ), // [I][AW-3]
                .i_aena     ( i_ena && (i_pair || (i_adr[2] == gb[0])) ), // [I][1]
                .i_awena    ( i_we              ), // [I][1]
                .i_awstrb   ( i_be              ), // [I][4]
                .i_awdat    ( i_wdat            ), // [I][32]
                .o_ardat    ( w_cpu[gb]         ), // [O][32]
                .i_bclk     ( i_clk             ), // [I][1]    The sprite engine's port
                .i_brst_n   ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
                .i_badr     ( r_adr             ), // [I][AW-3]
                .i_bena     ( r_busy && w_step  ), // [I][1]
                .i_bwena    ( 1'b0              ), // [I][1]    Never written here
                .i_bwstrb   ( 4'd0              ), // [I][4]
                .i_bwdat    ( 32'd0             ), // [I][32]
                .o_brdat    ( w_beat[32*gb +: 32] )); // [O][32]
        end : gen_bank
    endgenerate

endmodule : greek_ram
`default_nettype wire
