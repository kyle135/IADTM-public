//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        vga_pmod_pattern.sv
//  Module:      vga_pmod_pattern
//  Description:
//      Test-pattern generator for a 4:4:4 VGA output such as the iCESugar PMOD-VGA. It
//      turns the raster position from vga_syn_counters into a registered 12-bit colour,
//      one clock after the position, and drives black outside the active area.
//
//      Patterns (i_pattern):
//        0  Eight colour bars (white, yellow, cyan, green, magenta, red, blue, black)
//           over a sixteen-step grey ramp in the bottom quarter.
//        1  32 x 32 checkerboard with a one-pixel red border (geometry, overscan).
//        2  Four sixteen-step ramps, one per quarter of the screen: red, green, blue,
//           grey. Each step must be brighter than the one to its left; a step that
//           goes darker shows a swapped or reversed bit in that channel.
//        3  Solid colour from i_colour, each channel fully on or off.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_pmod_pattern
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         H_ACTIVE = 640,       // Active pixels per line
    parameter int         V_ACTIVE = 480        // Active lines per frame
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Pixel clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Pattern controls                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]    i_pattern,            // Pattern select
    input  wire  [2:0]    i_colour,             // Solid colour {B, G, R}
    //------------------------------------------//---------------------------------------
    // Raster position                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [10:0]   i_h_count,            // Pixel within the line (0 = first active)
    input  wire  [10:0]   i_v_count,            // Line within the frame (0 = first active)
    input  wire           i_active,             // Inside the active area
    //------------------------------------------//---------------------------------------
    // Colour out (registered)                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_r,                  // Red
    output logic [3:0]    o_g,                  // Green
    output logic [3:0]    o_b                   // Blue
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int         BAR_W       = H_ACTIVE / 8;       // Colour bar width (80 px)
    localparam int         STEP_W      = H_ACTIVE / 16;      // Ramp step width (40 px)
    localparam int         QUARTER_H   = V_ACTIVE / 4;       // Ramp band height (120 lines)
    localparam int         CHECK_BIT   = 5;                  // 32 x 32 checker squares
    localparam logic [1:0] PAT_BARS    = 2'd0;               // Bars over a grey ramp
    localparam logic [1:0] PAT_CHECKER = 2'd1;               // Checkerboard and border
    localparam logic [1:0] PAT_RAMPS   = 2'd2;               // Per-channel ramps
    localparam logic [1:0] PAT_SOLID   = 2'd3;               // Solid colour

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [2:0]           c_bar;                // Colour bar index (0-7)
    logic [3:0]           c_step;               // Ramp step index (0-15)
    logic [1:0]           c_band;               // Ramp band index (0-3)
    logic                 c_border;             // On the outermost active pixel ring
    logic                 c_check;              // Checker square is white
    logic [11:0]          c_rgb;                // Selected colour {R, G, B}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_border = (i_h_count == 11'd0) || (i_h_count == 11'(H_ACTIVE - 1)) ||
                      (i_v_count == 11'd0) || (i_v_count == 11'(V_ACTIVE - 1));
    assign c_check  = i_h_count[CHECK_BIT] ^ i_v_count[CHECK_BIT];

    // Indices by comparison, so the widths need not be powers of two. The loops run
    // upward, so the last threshold passed sets the index.
    always_comb begin : INDEX
        c_bar  = 3'd0;
        c_step = 4'd0;
        c_band = 2'd0;
        for (int k = 1; k < 8; k++) begin
            if (i_h_count >= 11'(k * BAR_W)) c_bar = 3'(k);
        end
        for (int k = 1; k < 16; k++) begin
            if (i_h_count >= 11'(k * STEP_W)) c_step = 4'(k);
        end
        for (int k = 1; k < 4; k++) begin
            if (i_v_count >= 11'(k * QUARTER_H)) c_band = 2'(k);
        end
    end : INDEX

    always_comb begin : PATTERN_SELECT
        case (i_pattern)
            // Bar k: R = ~k[1], G = ~k[2], B = ~k[0] gives white, yellow, cyan, green,
            // magenta, red, blue, black. The bottom quarter is the grey ramp.
            PAT_BARS:    c_rgb = (c_band == 2'd3) ? {c_step, c_step, c_step} :
                                 {{4{~c_bar[1]}}, {4{~c_bar[2]}}, {4{~c_bar[0]}}};
            PAT_CHECKER: c_rgb = c_border ? 12'hF00 : (c_check ? 12'hFFF : 12'h000);
            PAT_RAMPS: begin
                case (c_band)
                    2'd0:    c_rgb = {c_step, 4'h0,   4'h0  };
                    2'd1:    c_rgb = {4'h0,   c_step, 4'h0  };
                    2'd2:    c_rgb = {4'h0,   4'h0,   c_step};
                    default: c_rgb = {c_step, c_step, c_step};
                endcase
            end
            PAT_SOLID:   c_rgb = {{4{i_colour[0]}}, {4{i_colour[1]}}, {4{i_colour[2]}}};
            default:     c_rgb = 12'h000;
        endcase
    end : PATTERN_SELECT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COLOUR_REG
        if (!i_rst_n || !i_active) begin
            o_r <= 4'h0;
            o_g <= 4'h0;
            o_b <= 4'h0;
        end
        else begin
            o_r <= c_rgb[11:8];
            o_g <= c_rgb[7:4];
            o_b <= c_rgb[3:0];
        end
    end : COLOUR_REG

endmodule : vga_pmod_pattern
`default_nettype wire
