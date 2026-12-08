//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_vout.sv
//  Module:      ng_vout
//  Description:
//      Neo Geo video output (Gate 5): picks each pixel's palette color, reads it from
//      ng_palette's video port, converts it to 8-bit RGB and gives it with the syncs.
//      An opaque fix pixel shows its color; else a sprite pixel (ng_sprite, Gate 6)
//      shows its color; any other active pixel shows the backdrop, the last color of
//      the bank (index $FFF).
//
//      Color: a palette word is {dark, R0, G0, B0, R4-R1, G4-G1, B4-B1}. Each channel is
//      the six bits {X4-X1, X0, !dark}, widened to eight by repeating its top two bits:
//      $8000 (dark, every channel bit 0) is black, $7FFF is white, and $0000 is
//      (4, 4, 4), the dark bit's step. With the shadow latch (REG_SHADOW) set, each
//      channel is halved. Outside the active picture the RGB outputs are 0. This
//      conversion is this design's: the board's resistor network gives other levels.
//
//      Syncs, from the raster (ng_lspc), active high: o_hs for pixels 0-28 of each line,
//      o_vs for the first 8 lines of each frame (lines $F8-$FF, or $C8-$CF in the
//      312-line mode), o_de for the active picture (pixels 30-349 of lines $110-$1EF).
//      These positions are this design's; the board's scan doubler (Gate 10) sets its
//      own.
//
//      Timing: each output is registered at a pixel enable and holds the pixel of the
//      previous enable, so every output (colors and syncs alike) is one pixel behind the
//      raster. o_ce pulses in the master clock after each change.
//
//  Date:        2026-11-24 (sprites 2026-12-06)
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_vout
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_pix,             // Pixel clock enable
    //------------------------------------------//---------------------------------------
    // Raster and layers                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 8:0]   i_hcnt,               // Pixel in the line (ng_lspc)
    input  wire  [ 8:0]   i_line,               // Line counter (ng_lspc)
    input  wire           i_pal_mode,           // 312-line mode (ng_lspc)
    input  wire           i_fix_de,             // ng_fix: active (registered at the enable)
    input  wire           i_fix_opaque,         // ng_fix: an opaque fix pixel
    input  wire  [ 7:0]   i_fix_idx,            // ng_fix: {palette, color}
    input  wire           i_spr_opaque,         // ng_sprite: a sprite pixel
    input  wire  [11:0]   i_spr_idx,            // ng_sprite: {palette, color}
    input  wire           i_shadow,             // REG_SHADOW (system latch bit 0)
    //------------------------------------------//---------------------------------------
    // Palette video port                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [11:0]   o_pal_idx,            // Color index
    input  wire  [15:0]   i_pal_color,          // Color, one clock after the index
    //------------------------------------------//---------------------------------------
    // Video                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce,                 // Pulse: the outputs below are a new pixel
    output logic          o_de,                 // Active picture
    output logic          o_hs,                 // Horizontal sync
    output logic          o_vs,                 // Vertical sync
    output logic [ 7:0]   o_r,                  // Red
    output logic [ 7:0]   o_g,                  // Green
    output logic [ 7:0]   o_b                   // Blue
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [11:0] BACKDROP   = 12'hFFF;    // Last color of the bank
    localparam logic [8:0]  HS_LAST    = 9'd28;      // Last pixel of horizontal sync
    localparam logic [8:0]  VS_LINES   = 9'd8;       // Lines of vertical sync
    localparam logic [8:0]  FIRST_N    = 9'h0F8;     // First line, 264 lines
    localparam logic [8:0]  FIRST_P    = 9'h0C8;     // First line, 312 lines

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_hs_q;                       // Syncs of the pixel at the last enable
    logic         r_vs_q;
    logic         r_ce;                         // o_ce
    logic         r_de;                         // Outputs
    logic         r_hs;
    logic         r_vs;
    logic [ 7:0]  r_r;
    logic [ 7:0]  r_g;
    logic [ 7:0]  r_b;

    // Combinational signals
    logic [ 8:0]  c_first;                      // First line of the mode
    logic [ 5:0]  c_r6;                         // Six-bit channels
    logic [ 5:0]  c_g6;
    logic [ 5:0]  c_b6;
    logic [ 7:0]  c_r8;                         // Eight-bit channels, before the shadow
    logic [ 7:0]  c_g8;
    logic [ 7:0]  c_b8;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_first   = i_pal_mode ? FIRST_P : FIRST_N;
    assign o_pal_idx = i_fix_opaque ? {4'd0, i_fix_idx} : i_spr_opaque ? i_spr_idx : BACKDROP;
    assign c_r6      = {i_pal_color[11:8], i_pal_color[14], !i_pal_color[15]};
    assign c_g6      = {i_pal_color[ 7:4], i_pal_color[13], !i_pal_color[15]};
    assign c_b6      = {i_pal_color[ 3:0], i_pal_color[12], !i_pal_color[15]};
    assign c_r8      = {c_r6, c_r6[5:4]};
    assign c_g8      = {c_g6, c_g6[5:4]};
    assign c_b8      = {c_b6, c_b6[5:4]};

    assign o_ce = r_ce;
    assign o_de = r_de;
    assign o_hs = r_hs;
    assign o_vs = r_vs;
    assign o_r  = r_r;
    assign o_g  = r_g;
    assign o_b  = r_b;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : OUTPUT
        if (!i_rst_n) begin
            r_hs_q <= 1'b0;
            r_vs_q <= 1'b0;
            r_ce   <= 1'b0;
            r_de   <= 1'b0;
            r_hs   <= 1'b0;
            r_vs   <= 1'b0;
            r_r    <= 8'd0;
            r_g    <= 8'd0;
            r_b    <= 8'd0;
        end
        else begin
            r_ce <= i_ce_pix;
            if (i_ce_pix) begin
                // The pixel ng_fix registered at the last enable, and its syncs.
                r_de <= i_fix_de;
                r_hs <= r_hs_q;
                r_vs <= r_vs_q;
                r_r  <= !i_fix_de ? 8'd0 : (i_shadow ? {1'b0, c_r8[7:1]} : c_r8);
                r_g  <= !i_fix_de ? 8'd0 : (i_shadow ? {1'b0, c_g8[7:1]} : c_g8);
                r_b  <= !i_fix_de ? 8'd0 : (i_shadow ? {1'b0, c_b8[7:1]} : c_b8);
                // This enable's pixel, for the next.
                r_hs_q <= (i_hcnt <= HS_LAST);
                r_vs_q <= (i_line >= c_first) && (i_line < c_first + VS_LINES);
            end
        end
    end : OUTPUT

endmodule : ng_vout
`default_nettype wire
