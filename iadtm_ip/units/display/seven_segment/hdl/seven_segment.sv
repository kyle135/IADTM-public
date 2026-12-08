//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        seven_segment.sv
//  Module:      seven_segment
//  Description:
//      Generic 4-digit common-anode 7-segment LED display driver. Takes a 16-bit
//      value (four hex nibbles) and time-multiplexes the four digits across the
//      shared segment-cathode bus.
//
//      Outputs are active-low at the pad (common-anode panels):
//          dig[i] = 0  -> digit i is the active digit this refresh slot
//          seg[j] = 0  -> segment j is lit
//      seg bit layout: { dp, g, f, e, d, c, b, a } (seg[7]=dp, seg[6:0]=gfedcba).
//
//      Refresh: a digit-rate divider crosses (CLK_HZ / (REFRESH_HZ * 4)) cycles per
//      slot, so the per-digit refresh rate is REFRESH_HZ (default 200 Hz, total
//      bus rate 800 Hz — well above flicker fusion).
//---------------------------------------------------------------------------------------
`default_nettype none
module seven_segment
#(  //-------------------------------------//------------------------------------------
    // Parameters                          // Descriptions
    //-------------------------------------//------------------------------------------
    parameter int CLK_HZ     = 50_000_000, // Input clock frequency in Hz
    parameter int REFRESH_HZ = 200         // Per-digit refresh rate (full bus 4x this)
)  (//-------------------------------------//------------------------------------------
    // Clocks and resets                   // Descriptions
    //-------------------------------------//------------------------------------------
    input  wire        clk,                // System clock
    input  wire        rst_n,               // Active-low asynchronous reset

    //-------------------------------------//------------------------------------------
    // Display data                        // Descriptions
    //-------------------------------------//------------------------------------------
    input  wire [15:0] value,              // 4 hex nibbles: {dig3, dig2, dig1, dig0}
    input  wire [ 3:0] dp,                 // Decimal-point enable per digit (1 = lit)

    //-------------------------------------//------------------------------------------
    // 7-segment pads (active-low)         // Descriptions
    //-------------------------------------//------------------------------------------
    output reg  [ 3:0] dig,                // Digit-select, one-hot active-low
    output reg  [ 7:0] seg                 // Segment cathodes: [7]=dp [6:0]=gfedcba
);

    //-----------------------------------------------------------------------------------
    // XST doesn't support the $clog2 system function; this is the standard
    // synthesizable replacement (ceil(log2(value)), matches $clog2 semantics).
    //-----------------------------------------------------------------------------------
    function integer clog2;
        input integer value;
        integer v;
        begin
            v = value - 1;
            for (clog2 = 0; v > 0; clog2 = clog2 + 1)
                v = v >> 1;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Refresh divider: each tick advances the active digit
    //-----------------------------------------------------------------------------------
    localparam int  DIV      = (CLK_HZ + REFRESH_HZ * 4 - 1) / (REFRESH_HZ * 4);
    localparam int  DIV_W    = (DIV > 1) ? clog2(DIV) : 1;
    // Unsigned terminal count. A DIV_W'(DIV - 1) cast is signed (DIV is an int);
    // sv2v keeps it signed, and XST 14.7 then never matches it against the
    // unsigned tick_cnt when bit DIV_W-1 is set, so the digit never advanced.
    localparam logic [DIV_W-1:0] TICK_MAX = DIV - 1;

    reg [DIV_W-1:0] tick_cnt;
    reg [    1:0]   digit_idx;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tick_cnt  <= '0;
            digit_idx <= 2'd0;
        end else if (tick_cnt == TICK_MAX) begin
            tick_cnt  <= '0;
            digit_idx <= digit_idx + 2'd1;
        end else begin
            tick_cnt  <= tick_cnt + 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Active nibble + decimal-point select for the current digit slot
    //-----------------------------------------------------------------------------------
    reg [3:0]  nibble;
    reg        dp_lit;
    always_comb begin
        case (digit_idx)
            2'd0: begin nibble = value[ 3: 0]; dp_lit = dp[0]; end
            2'd1: begin nibble = value[ 7: 4]; dp_lit = dp[1]; end
            2'd2: begin nibble = value[11: 8]; dp_lit = dp[2]; end
            2'd3: begin nibble = value[15:12]; dp_lit = dp[3]; end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Hex -> 7-segment lookup (active-low cathodes for common-anode panels)
    //  bit order: gfedcba
    //
    //   aaa
    //  f   b
    //   ggg
    //  e   c
    //   ddd  dp
    //-----------------------------------------------------------------------------------
    reg [6:0] gfedcba;
    always_comb begin
        case (nibble)
            4'h0: gfedcba = 7'b1000000;
            4'h1: gfedcba = 7'b1111001;
            4'h2: gfedcba = 7'b0100100;
            4'h3: gfedcba = 7'b0110000;
            4'h4: gfedcba = 7'b0011001;
            4'h5: gfedcba = 7'b0010010;
            4'h6: gfedcba = 7'b0000010;
            4'h7: gfedcba = 7'b1111000;
            4'h8: gfedcba = 7'b0000000;
            4'h9: gfedcba = 7'b0010000;
            4'hA: gfedcba = 7'b0001000;
            4'hB: gfedcba = 7'b0000011;
            4'hC: gfedcba = 7'b1000110;
            4'hD: gfedcba = 7'b0100001;
            4'hE: gfedcba = 7'b0000110;
            4'hF: gfedcba = 7'b0001110;
            default: gfedcba = 7'b1111111;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Drive pads
    //-----------------------------------------------------------------------------------
    always_comb begin
        seg = { ~dp_lit, gfedcba };     // dp active-low
        case (digit_idx)
            2'd0: dig = 4'b1110;
            2'd1: dig = 4'b1101;
            2'd2: dig = 4'b1011;
            2'd3: dig = 4'b0111;
        endcase
    end

endmodule
`default_nettype wire
