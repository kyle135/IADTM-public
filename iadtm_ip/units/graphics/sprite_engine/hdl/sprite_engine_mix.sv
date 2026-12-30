//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_mix.sv
//  Module:      sprite_engine_mix
//  Description:
//      The last stage before the display (specification, section 7's step 5 and its
//      priority): what the sprites made of a dot, over as much of what is behind them as they
//      leave uncovered. Behind them is the line's backdrop, or with BG_IN a picture from
//      another unit, dot by dot.
//
//      BG_IN = 1: a dot from the line buffer and a dot of the background are taken together, in
//      the same clock, or neither is. The sprites are seen if the PRI of the first one drawn there
//      is at least the background dot's priority; otherwise the dot is as good as empty, and the
//      background is seen as it came. Where no sprite was drawn C and K are 0, so that PRI doesn't
//      matter. This takes a stage of its own, so a line's first dot comes a clock later than
//      with the backdrop.
//
//      Then the multiplication by what isn't covered, 256 - K, and the sum onto the output
//      register. All stages stand still while the display doesn't take the dot. While a dot of
//      the background is waited for, those before it move on.
//
//      A line that begins drops what is still here of the line before. The source of the
//      background has to do the same: its next dot is the first of the new line. The output
//      of another sprite engine on the same raster does just that.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_mix
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit          BG_IN = 1'b0         // A background comes in; 0: the backdrop
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    input  wire            i_stop,              // A line or a frame begins: drop everything
    //------------------------------------------//---------------------------------------
    // Dots from the line buffer                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_dot_valid,         // A dot
    output logic           o_dot_ready,         // It is taken
    input  wire            i_dot_last,          // The line's last
    input  wire  [23:0]    i_dot_rgb,           // C, {R, G, B}
    input  wire  [8:0]     i_dot_cover,         // K, 0 to 256
    input  wire  [2:0]     i_dot_pri,           // PRI of the first sprite drawn there, if there is one
    input  wire  [23:0]    i_backdrop,          // The line's backdrop, for all of its dots
    //------------------------------------------//---------------------------------------
    // Incoming background                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_bg_valid,          // A dot is there
    output logic           o_bg_ready,          // It is taken
    input  wire  [23:0]    i_bg_rgb,            // {R, G, B}
    input  wire  [2:0]     i_bg_pri,            // Its priority
    //------------------------------------------//---------------------------------------
    // Picture                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_pix_valid,         // A dot is there
    input  wire            i_pix_ready,         // It is taken
    output logic [23:0]    o_pix_rgb,           // {R, G, B}
    output logic           o_pix_last           // The line's last dot
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_valid;                // The background has been multiplied
    logic               r_last;
    logic [23:0]        r_rgb;
    logic [47:0]        r_back;                 // {R, G, B}, 16 bits each

    // Combinational signals
    logic               c_move;                 // The dots move on
    logic [23:0]        c_sum;

    // Wire / connectivity signals
    wire                w_valid;                // The dot to be multiplied
    wire                w_last;
    wire  [23:0]        w_rgb;                  // What the sprites give,
    wire  [8:0]         w_free;                 // how much of what is behind them is seen,
    wire  [23:0]        w_back;                 // and that
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_move   = !o_pix_valid || i_pix_ready;
    assign w_unused = &{1'b0, r_back};

    // The halves for rounding are in the products
    function automatic logic [7:0] added(input logic [7:0] a, input logic [7:0] b);
        logic [8:0] sum;
        sum   = {1'b0, a} + {1'b0, b};
        added = sum[8] ? 8'hFF : sum[7:0];
    endfunction
    always_comb begin : ADD
        for (int c = 0; c < 3; c++) c_sum[8*c +: 8] = added(r_rgb[8*c +: 8], r_back[16*c+8 +: 8]);
    end : ADD

    //-----------------------------------------------------------------------------------
    // What is behind the sprites
    //-----------------------------------------------------------------------------------
    generate
        if (BG_IN) begin : gen_background
            logic        r_in_valid;            // A dot and its background are there
            logic        r_in_last;
            logic [23:0] r_in_rgb;
            logic [8:0]  r_in_free;
            logic [23:0] r_in_back;
            logic        c_seen;                // The sprites are in front
            wire         w_unused_backdrop;

            assign w_unused_backdrop = &{1'b0, i_backdrop};
            assign o_dot_ready   = c_move && i_bg_valid;
            assign o_bg_ready    = c_move && i_dot_valid;
            assign c_seen        = (i_dot_pri >= i_bg_pri);

            always_ff @(posedge i_clk) begin : JOIN
                if (!i_rst_n || i_stop) r_in_valid <= 1'b0;
                else if (c_move)        r_in_valid <= i_dot_valid && i_bg_valid;
                if (c_move) begin
                    r_in_last <= i_dot_last;
                    r_in_rgb  <= c_seen ? i_dot_rgb : 24'd0;
                    r_in_free <= c_seen ? 9'd256 - i_dot_cover : 9'd256;
                    r_in_back <= i_bg_rgb;
                end
            end : JOIN

            assign w_valid = r_in_valid;
            assign w_last  = r_in_last;
            assign w_rgb   = r_in_rgb;
            assign w_free  = r_in_free;
            assign w_back  = r_in_back;
        end : gen_background
        else begin : gen_backdrop
            wire         w_unused_background;

            assign w_unused_background = &{1'b0, i_bg_valid, i_bg_rgb, i_bg_pri, i_dot_pri};
            assign o_dot_ready     = c_move;
            assign o_bg_ready      = 1'b0;
            assign w_valid         = i_dot_valid;
            assign w_last          = i_dot_last;
            assign w_rgb           = i_dot_rgb;
            assign w_free          = 9'd256 - i_dot_cover;
            assign w_back          = i_backdrop;
        end : gen_backdrop
    endgenerate

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MIX
        if (!i_rst_n || i_stop) begin
            r_valid     <= 1'b0;
            o_pix_valid <= 1'b0;
        end
        else if (c_move) begin
            r_valid     <= w_valid;
            o_pix_valid <= r_valid;
        end
        if (c_move) begin
            r_last <= w_last;
            r_rgb  <= w_rgb;
            // R and B share a multiplier: with its half each stays within 16 bits
            {r_back[47:32], r_back[15:0]} <= 32'({w_back[23:16], 8'd0, w_back[7:0]} * 33'(w_free) + 33'h0080_0080);
            r_back[31:16] <= 16'(w_back[15:8]) * 16'(w_free) + 16'd128;
            o_pix_last <= r_last;
            o_pix_rgb  <= c_sum;
        end
    end : MIX

endmodule : sprite_engine_mix
`default_nettype wire
