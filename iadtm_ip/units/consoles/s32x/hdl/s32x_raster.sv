//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_raster.sv
//  Module:      s32x_raster
//  Description:
//      The 32X's own line and frame counters (NTSC), locked to the Mega Drive's picture.
//      Sega's 32X Hardware Manual, section 3.3, in master clocks:
//
//        a line       3,420: 2,560 of display, then 860 of H blank
//        a frame      262 lines: 224 of display, 38 of V blank
//        V blank      changes 224 clocks after an H blank starts
//
//      o_h = 0 is the clock in which md's first pixel of a line comes out (i_de rises);
//      o_v = 0 is the first line after i_vsync_n. Without i_de (V blank, or md in reset)
//      the counters run on by themselves.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_raster
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // md                                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_de,                 // Picture area
    input  wire           i_vsync_n,            // Vertical sync
    //------------------------------------------//---------------------------------------
    // Raster                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [11:0]   o_h,                  // Master clock in the line, 0-3419
    output logic [ 8:0]   o_v,                  // Line, 0-261
    output logic          o_hblk,               // H blank
    output logic          o_vblk                // V blank
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [11:0] H_LAST  = 12'd3419;
    localparam logic [11:0] H_BLANK = 12'd2560;
    localparam logic [11:0] H_VBLK  = H_BLANK + 12'd224;
    localparam logic [ 8:0] V_LAST  = 9'd261;
    localparam logic [ 8:0] V_SHOWN = 9'd224;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic         r_de;
    logic         r_top;                        // The next picture line is line 0
    logic         c_start;                      // md's line starts
    logic [11:0]  c_h;
    logic [ 8:0]  c_v;

    assign c_start = i_de && !r_de;

    always_comb begin : NEXT
        c_h = (o_h == H_LAST) ? 12'd0 : o_h + 12'd1;
        c_v = o_v;
        if (o_h == H_LAST) c_v = (o_v == V_LAST) ? 9'd0 : o_v + 9'd1;
        if (c_start) begin
            c_h = 12'd0;
            if (r_top) c_v = 9'd0;
        end
    end : NEXT

    always_ff @(posedge i_clk) begin : COUNT
        if (!i_rst_n) begin
            r_de   <= 1'b0;
            r_top  <= 1'b1;
            o_h    <= 12'd0;
            o_v    <= 9'd0;
            o_hblk <= 1'b0;
            o_vblk <= 1'b0;
        end
        else begin
            r_de   <= i_de;
            o_h    <= c_h;
            o_v    <= c_v;
            o_hblk <= (c_h >= H_BLANK);
            if (c_h == H_VBLK) o_vblk <= (c_v >= V_SHOWN - 9'd1) && (c_v != V_LAST);
            if (!i_vsync_n)
                r_top <= 1'b1;
            else if (c_start)
                r_top <= 1'b0;
        end
    end : COUNT

endmodule : s32x_raster
`default_nettype wire
