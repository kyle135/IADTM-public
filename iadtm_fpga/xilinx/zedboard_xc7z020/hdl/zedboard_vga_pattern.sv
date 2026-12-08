//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_vga_pattern.sv
//  Module:      zedboard_vga_pattern
//  Description:
//      Test-pattern generator for the ZedBoard's 4:4:4 resistor-ladder VGA port. It
//      turns the raster position from vga_syn_counters into a registered 12-bit
//      colour, one clock after the position, and drives black outside the active
//      area. Patterns: 0 = eight colour bars (white, yellow, cyan, green, magenta,
//      red, blue, black), 1 = 32 x 32 checkerboard with a one-pixel red border,
//      2 = sixteen-step grey ramp, 3 = solid colour from i_colour (2 bits a channel).
//
//  Date:        2026-12-03
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_vga_pattern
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
    input  wire  [5:0]    i_colour,             // Solid colour {B[1:0], G[1:0], R[1:0]}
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
    localparam int         BAR_W       = H_ACTIVE / 8;   // Colour bar width (80 px)
    localparam int         STEP_W      = H_ACTIVE / 16;  // Grey step width (40 px)
    localparam int         CHECK_BIT   = 5;              // 32 x 32 checker squares
    localparam logic [1:0] PAT_BARS    = 2'd0;           // Colour bars
    localparam logic [1:0] PAT_CHECKER = 2'd1;           // Checkerboard and border
    localparam logic [1:0] PAT_GREY    = 2'd2;           // Grey ramp
    localparam logic [1:0] PAT_SOLID   = 2'd3;           // Solid colour

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [2:0]           c_bar;                // Colour bar index (0-7)
    logic [3:0]           c_step;               // Grey step index (0-15)
    logic                 c_border;             // On the outermost active pixel ring
    logic                 c_check;              // Checker square is white
    logic [11:0]          c_rgb;                // Selected colour {R, G, B}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_border = (i_h_count == 11'd0) || (i_h_count == 11'(H_ACTIVE - 1)) ||
                      (i_v_count == 11'd0) || (i_v_count == 11'(V_ACTIVE - 1));
    assign c_check  = i_h_count[CHECK_BIT] ^ i_v_count[CHECK_BIT];

    // Column indices by comparison, so the widths need not be powers of two. The
    // loops run upward, so the last threshold passed sets the index.
    always_comb begin : COLUMN_INDEX
        c_bar  = 3'd0;
        c_step = 4'd0;
        for (int k = 1; k < 8; k++) begin
            if (i_h_count >= 11'(k * BAR_W)) c_bar = 3'(k);
        end
        for (int k = 1; k < 16; k++) begin
            if (i_h_count >= 11'(k * STEP_W)) c_step = 4'(k);
        end
    end : COLUMN_INDEX

    always_comb begin : PATTERN_SELECT
        case (i_pattern)
            // Bar k: R = ~k[1], G = ~k[2], B = ~k[0] gives white, yellow, cyan,
            // green, magenta, red, blue, black.
            PAT_BARS:    c_rgb = {{4{~c_bar[1]}}, {4{~c_bar[2]}}, {4{~c_bar[0]}}};
            PAT_CHECKER: c_rgb = c_border ? 12'hF00 : (c_check ? 12'hFFF : 12'h000);
            PAT_GREY:    c_rgb = {c_step, c_step, c_step};
            PAT_SOLID:   c_rgb = {{2{i_colour[1:0]}}, {2{i_colour[3:2]}}, {2{i_colour[5:4]}}};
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

endmodule : zedboard_vga_pattern
`default_nettype wire
