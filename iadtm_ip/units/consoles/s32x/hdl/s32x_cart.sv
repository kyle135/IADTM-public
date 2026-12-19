//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_cart.sv
//  Module:      s32x_cart
//  Description:
//      One cartridge for the Mega Drive (through s32x_md_map) and the SH-2s, a word at a
//      time. Gate 2 needs it for the boot ROM's copy to SDRAM; Gate 3 settles the
//      priorities and times under load.
//
//      The cartridge port is the Mega Drive's as long as no SH-2 cycle is in progress, so
//      without one it takes exactly as long as without this module. An SH-2 cycle starts
//      when the Mega Drive is not reading and i_rv is 0 (RV = 1 keeps the ROM for the Mega
//      Drive; the SH-2 waits). A Mega Drive read that comes meanwhile waits for that one
//      word and goes next. The Mega Drive's write pulse cannot wait: it is kept and done
//      before its next read.
//
//      SH-2 side: i_s_req with the address and, for a write, i_s_we, data and enables,
//      held until o_s_ready (one clock, with the data of a read). A request may go away
//      before that.
//
//      Cartridge side: o_rd with o_adr until i_ready, which must mean that i_dat is the
//      word at o_adr. A bench or board whose memory answers a fixed time after the address
//      may tie i_ready high if that is at most SETTLE clocks. o_wr is a one-clock pulse.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_cart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         SETTLE = 2            // Clocks before i_ready counts (1-3)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_rv,                 // $A15106 D0: the SH-2s wait
    //------------------------------------------//---------------------------------------
    // Mega Drive (s32x_md_map)                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_m_rd,               // Read (level)
    input  wire           i_m_wr,               // Write pulse
    input  wire  [21:1]   i_m_adr,              // Word address
    input  wire  [ 1:0]   i_m_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_m_dat,              // Write data
    output logic [15:0]   o_m_dat,              // Read data
    output logic          o_m_ready,            // It is valid
    //------------------------------------------//---------------------------------------
    // SH-2s                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_req,              // Cycle request
    input  wire           i_s_we,               // Write
    input  wire  [21:1]   i_s_adr,              // Word address
    input  wire  [ 1:0]   i_s_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_s_dat,              // Write data
    output logic [15:0]   o_s_dat,              // Read data
    output logic          o_s_ready,            // Done
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rd,                 // Read (level)
    output logic          o_wr,                 // Write pulse
    output logic [21:1]   o_adr,                // Word address
    output logic [ 1:0]   o_be,                 // Byte enables {even, odd}
    output logic [15:0]   o_dat,                // Write data
    input  wire  [15:0]   i_dat,                // Read data
    input  wire           i_ready               // It is the word at o_adr
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_sh2;                        // The port is the SH-2s'
    logic [ 1:0]  r_wait;                       // Clocks until i_ready counts
    logic         r_wpend;                      // A Mega Drive write was kept
    logic [21:1]  r_wadr;
    logic [ 1:0]  r_wbe;
    logic [15:0]  r_wdat;

    // Combinational signals
    logic         c_start;                      // An SH-2 cycle starts

    assign c_start = !r_sh2 && i_s_req && !i_rv && !i_m_rd && !i_m_wr && !r_wpend;

    always_ff @(posedge i_clk) begin : OWNER
        if (!i_rst_n) begin
            r_sh2   <= 1'b0;
            r_wait  <= 2'd0;
            r_wpend <= 1'b0;
        end
        else begin
            if (r_wait != 2'd0) r_wait <= r_wait - 2'd1;
            if (c_start) begin
                r_sh2  <= 1'b1;
                r_wait <= 2'(SETTLE);
            end
            else if (r_sh2 && (o_s_ready || !i_s_req)) begin
                r_sh2  <= 1'b0;
                r_wait <= 2'(SETTLE);
            end
            if (r_sh2 && i_m_wr) begin
                r_wpend <= 1'b1;
                r_wadr  <= i_m_adr;
                r_wbe   <= i_m_be;
                r_wdat  <= i_m_dat;
            end
            else if (!r_sh2)
                r_wpend <= 1'b0;
            if (!r_sh2 && r_wpend) r_wait <= 2'(SETTLE);
        end
    end : OWNER

    assign o_s_ready = r_sh2 && i_s_req && (r_wait == 2'd0) && (i_s_we || i_ready);
    assign o_s_dat   = i_dat;
    assign o_m_ready = !r_sh2 && !r_wpend && (r_wait == 2'd0) && i_ready;
    assign o_m_dat   = i_dat;

    always_comb begin : CARTRIDGE
        o_rd  = i_m_rd;
        o_wr  = i_m_wr;
        o_adr = i_m_adr;
        o_be  = i_m_be;
        o_dat = i_m_dat;
        if (r_sh2) begin
            o_rd  = i_s_req && !i_s_we;
            o_wr  = o_s_ready && i_s_we;
            o_adr = i_s_adr;
            o_be  = i_s_be;
            o_dat = i_s_dat;
        end
        else if (r_wpend) begin
            o_rd  = 1'b0;
            o_wr  = 1'b1;
            o_adr = r_wadr;
            o_be  = r_wbe;
            o_dat = r_wdat;
        end
    end : CARTRIDGE

endmodule : s32x_cart
`default_nettype wire
