//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_cart.sv
//  Module:      s32x_cart
//  Description:
//      One cartridge for the Mega Drive (through s32x_md_map) and the SH-2s, a word at a
//      time. The manual (3.4, "ROM Access Competition"): when both ask at the same time the
//      SH-2 goes first, and the second waits until the first's access is finished.
//
//      So a Mega Drive read and an SH-2 cycle that start on one clock are taken SH-2 first;
//      otherwise the one that came first goes first, and with both asking all the time they
//      take turns. The Mega Drive's word is kept when it comes, for as long as its read
//      lasts: a 68000 bus cycle or a DMA goes on long after it, and the SH-2 does not have
//      to wait for that. i_rv = 1 keeps the ROM for the Mega Drive; the SH-2 waits.
//      Without an SH-2 cycle the Mega Drive's read takes as long as without this module.
//      Its write pulse cannot wait: it is kept and done before its next read.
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
    logic         r_m_rd;                       // The Mega Drive's port, a clock ago
    logic [21:1]  r_m_adr;
    logic [ 1:0]  r_m_set;                      // Clocks until its read's i_ready counts
    logic         r_got;                        // r_got_dat is the word at r_m_adr
    logic [15:0]  r_got_dat;
    logic         r_wpend;                      // A Mega Drive write was kept
    logic [21:1]  r_wadr;
    logic [ 1:0]  r_wbe;
    logic [15:0]  r_wdat;

    // Combinational signals
    logic         c_m_same;                     // The Mega Drive's read goes on
    logic         c_m_hit;                      // ... and its word is kept
    logic         c_m_mine;                     // The port is the Mega Drive's
    logic         c_start;                      // An SH-2 cycle starts

    assign c_m_same = i_m_rd && r_m_rd && (i_m_adr == r_m_adr);
    assign c_m_hit  = c_m_same && r_got;
    assign c_m_mine = !r_sh2 && !r_wpend && (r_wait == 2'd0);
    assign c_start  = !r_sh2 && i_s_req && !i_rv && !i_m_wr && !r_wpend && (!c_m_same || c_m_hit);

    always_ff @(posedge i_clk) begin : MD_WORD
        r_m_adr <= i_m_adr;
        if (!i_rst_n) begin
            r_m_rd  <= 1'b0;
            r_m_set <= 2'd0;
            r_got   <= 1'b0;
        end
        else begin
            r_m_rd <= i_m_rd;
            if (!c_m_same) begin
                r_m_set <= 2'(SETTLE - 1);
                r_got   <= 1'b0;
            end
            else if (!c_m_hit && c_m_mine) begin
                if (r_m_set != 2'd0) r_m_set <= r_m_set - 2'd1;
                else if (i_ready)    r_got   <= 1'b1;
            end
        end
        if (!c_m_hit) r_got_dat <= i_dat;
    end : MD_WORD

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
    assign o_m_ready = c_m_hit || (c_m_mine && i_ready);
    assign o_m_dat   = c_m_hit ? r_got_dat : i_dat;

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
