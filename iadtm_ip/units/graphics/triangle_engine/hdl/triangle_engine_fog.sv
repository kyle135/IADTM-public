//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_fog.sv
//  Module:      triangle_engine_fog
//  Description:
//      Between the texture unit and the line: what is far off fades to one colour (doc/FOG_SPEC.md, section 3).
//
//      HOW MUCH: worked out from a dot's depth while its texel is looked up, so it takes no time of its own. A dot shows its
//      depth here five clocks before it comes with its colour (i_early_w, i_valid).
//      MIX: colour + (fog - colour) x how much, in three clocks, a multiplier for each of red, green and blue. Light has
//      black for the fog's colour, so it only grows weaker.
//
//      Dots keep their order and their distance. With i_from 0 every colour goes through as it came.
//
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_fog
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // The line is over, finished or not
    output logic           o_busy,              // There are dots still to come
    //------------------------------------------//---------------------------------------
    // The picture's fog                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [23:0]    i_color,             // {R, G, B}
    input  wire  [7:0]     i_most,              // The most it may hide, of 255
    input  wire  [15:0]    i_from,              // W at which it begins, 0: nowhere
    input  wire  [15:0]    i_step,              // How fast it grows
    //------------------------------------------//---------------------------------------
    // Dots from the texture unit               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [19:0]    i_early_w,           // Five clocks before i_valid: the dot's depth,
    input  wire            i_early_through,     // and whether fog doesn't cover it
    input  wire            i_valid,             // A dot
    input  wire  [9:0]     i_x,                 // Its column
    input  wire  [19:0]    i_w,                 // Its depth, larger is nearer
    input  wire  [23:0]    i_rgb,               // {R, G, B}
    input  wire            i_add,               // It is light
    input  wire  [2:0]     i_clear,             // Eighths of what is behind it that are seen
    input  wire  [2:0]     i_pri,               // PRI
    //------------------------------------------//---------------------------------------
    // Dots to the line                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_valid,             // A dot
    output logic [9:0]     o_x,                 // As they came,
    output logic [19:0]    o_w,
    output logic [23:0]    o_rgb,               // but with the fog in front of it
    output logic           o_add,
    output logic [2:0]     o_clear,
    output logic [2:0]     o_pri
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [9:0]  x;
        logic [19:0] w;
        logic        add;
        logic [2:0]  clear;
        logic [2:0]  pri;
    } dot_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [19:0]        r_deep;                 // How far beyond the fog's beginning, in 1/16 W
    logic [35:0]        r_product;              // Times the step,
    logic [35:0]        r_grown;                // and a clock later, for timing
    logic [7:0]         r_much;                 // Of 255
    logic [8:0]         r_part;                 // Of 256; it comes with i_valid
    logic [1:0]         r_on;                   // Mix: a dot is at the difference, the product
    dot_t               r_dot [0:1];
    logic [8:0]         rd_part;
    logic signed [8:0]  rd_away [0:2];          // From the dot's colour to the fog's
    logic [7:0]         rd_rgb [0:2];
    logic signed [18:0] rm_away [0:2];
    logic [7:0]         rm_rgb [0:2];

    // Combinational signals
    logic [20:0]        c_deep;
    logic [17:0]        c_sum [0:2];

    // Wire / connectivity signals
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused = &{1'b0, r_grown[19:0], c_sum[0][17:16], c_sum[1][17:16], c_sum[2][17:16], c_sum[0][7:0], c_sum[1][7:0], c_sum[2][7:0]};
    assign c_deep   = {1'b0, i_from, 4'd0} - {1'b0, i_early_w};
    assign o_busy   = (r_on != 2'b00) || o_valid;

    always_comb begin : SUM
        for (int i = 0; i < 3; i++) c_sum[i] = 18'(rm_away[i]) + {2'd0, rm_rgb[i], 8'd128};
    end : SUM

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : HOW_MUCH
        r_deep    <= (c_deep[20] || i_early_through) ? 20'd0 : c_deep[19:0];
        r_product <= 36'(r_deep) * 36'(i_step);
        r_grown   <= r_product;
        r_much    <= (r_grown[35:20] > {8'd0, i_most}) ? i_most : r_grown[27:20];
        r_part    <= {1'b0, r_much} + 9'(r_much[7]);
    end : HOW_MUCH

    always_ff @(posedge i_clk) begin : MIX
        r_on     <= {r_on[0], i_valid};
        r_dot[0] <= '{x: i_x, w: i_w, add: i_add, clear: i_clear, pri: i_pri};
        r_dot[1] <= r_dot[0];
        rd_part  <= r_part;
        for (int i = 0; i < 3; i++) begin
            rd_away[i]      <= $signed({1'b0, i_add ? 8'd0 : i_color[8*i +: 8]}) - $signed({1'b0, i_rgb[8*i +: 8]});
            rd_rgb[i]       <= i_rgb[8*i +: 8];
            rm_away[i]      <= rd_away[i] * $signed({1'b0, rd_part});
            rm_rgb[i]       <= rd_rgb[i];
            o_rgb[8*i +: 8] <= c_sum[i][15:8];
        end
        o_valid <= r_on[1];
        {o_x, o_w, o_add, o_clear, o_pri} <= r_dot[1];
        if (!i_rst_n || i_stop) begin
            r_on    <= '0;
            o_valid <= 1'b0;
        end
    end : MIX

endmodule : triangle_engine_fog
`default_nettype wire
