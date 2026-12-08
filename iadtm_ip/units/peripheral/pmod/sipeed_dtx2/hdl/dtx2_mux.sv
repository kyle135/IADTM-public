//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dtx2_mux.sv
//  Module:      dtx2_mux
//  Description:
//      Digit multiplexer for the Sipeed PMOD-DTx2: two common-anode digits share
//      segment lines A-G, and SEL picks the lit digit. Shows each digit for
//      MUX_TICKS clocks, with BLANK_TICKS of all segments off at each switch so the
//      outgoing digit does not ghost into the incoming one. i_hold_left / i_hold_right
//      stop the switching on one digit (a check of the SEL line on its own).
//      Glyphs are {G,F,E,D,C,B,A}, active low, as the module wants them.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module dtx2_mux
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     MUX_TICKS   = 200_000,  // Clocks per digit (2 ms at 100 MHz)
    parameter integer     BLANK_TICKS = 1_000,    // Blank clocks at each switch
    parameter logic       SEL_LEFT    = 1'b1      // SEL level that lights the left digit
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire           i_rst,                // Synchronous reset, active high
    //------------------------------------------//---------------------------------------
    // Glyphs and controls                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [6:0]    i_glyph_l,            // Left digit,  {G..A} active low
    input  wire  [6:0]    i_glyph_r,            // Right digit, {G..A} active low
    input  wire           i_hold_left,          // Show only the left digit
    input  wire           i_hold_right,         // Show only the right digit
    //------------------------------------------//---------------------------------------
    // Module pins                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [6:0]    o_seg,                // {G..A}, active low
    output logic          o_sel                 // Digit select
);

    localparam integer    CW = $clog2(MUX_TICKS);

    logic [CW-1:0]        r_count;
    logic                 r_left;

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            r_count <= '0;
            r_left  <= 1'b0;
            o_sel   <= ~SEL_LEFT;
            o_seg   <= 7'h7F;
        end else begin
            if (r_count == CW'(MUX_TICKS - 1)) begin
                r_count <= '0;
                r_left  <= ~r_left;
            end else begin
                r_count <= r_count + 1'b1;
            end
            if (i_hold_left) begin
                o_sel <= SEL_LEFT;
                o_seg <= i_glyph_l;
            end else if (i_hold_right) begin
                o_sel <= ~SEL_LEFT;
                o_seg <= i_glyph_r;
            end else begin
                o_sel <= r_left ? SEL_LEFT : ~SEL_LEFT;
                o_seg <= (r_count < CW'(BLANK_TICKS)) ? 7'h7F : (r_left ? i_glyph_l : i_glyph_r);
            end
        end
    end

endmodule
`default_nettype wire
