//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        alu_multiply.sv
//  Module:      alu_multiply
//  Description:
//      Four-clock multiplier and multiply-accumulator for MULT, MULTU, MUL, MADD, MADDU,
//      MSUB and MSUBU, built when mips32_1's MULTIPLY_PIPE is 1. The core holds the
//      instruction in EX until o_done, as it holds a divide in alu_divide:
//
//        clock 1  four half-width products of the operands          -> r_ll, r_lh, r_hl, r_hh
//        clock 2  the products and the accumulator, carry-save; low half
//                 of the add                                       -> r_result low, r_hi_s, r_hi_k
//        clock 3  high half of the add, with the low half's carry  -> r_result high
//        clock 4  o_done: o_result is valid, straight from registers
//
//      The add is split over two clocks by registers, not by a faster adder: an area-driven
//      synthesis rebuilds a written-out carry-select adder as ripple carry chains.
//
//      A subtraction uses acc - p = ~(~acc + p), so it needs no second carry chain.
//
//  Date:        2026-12-23
//---------------------------------------------------------------------------------------
`default_nettype none
module alu_multiply
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D = 32,              // Data path width in bits (even)
    parameter integer      H = D / 2            // Half of it (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Core clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_start,              // Begin (ignored while busy)
    input  wire           i_abort,              // Drop the multiply in progress (exception)
    input  wire           i_signed,             // 1 = signed operands
    input  wire           i_accumulate,         // 1 = add to or subtract from i_acc
    input  wire           i_subtract,           // 1 = subtract the product (with i_accumulate)
    // Operands: held by the core from i_start until o_done
    input  wire [D-1:0]   i_a,                  // GPR[rs]
    input  wire [D-1:0]   i_b,                  // GPR[rt]
    input  wire [2*D-1:0] i_acc,                // {Hi, Lo}
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_done,               // Result valid this cycle (one pulse)
    output wire [2*D-1:0] o_result              // {Hi, Lo}, or the product for MUL
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    reg                    r_sum;               // Clock 2: the half-width products are valid
    reg                    r_high;              // Clock 3: the low half of the result is valid
    reg                    r_done;              // Clock 4: the result is valid
    reg         [2*H-1:0]  r_ll;                // a low  * b low, unsigned
    reg  signed [2*H+1:0]  r_lh;                // a low  * b high
    reg  signed [2*H+1:0]  r_hl;                // a high * b low
    reg         [2*H-1:0]  r_hh;                // a high * b high, modulo 2^D
    reg         [D-1:0]    r_hi_s, r_hi_k;      // High half still to add, carry-save
    reg                    r_carry;             // Carry out of the low half
    reg         [2*D-1:0]  r_result;

    // Combinational signals
    wire signed [H:0]      c_a_lo, c_a_hi;      // Operand halves with a sign bit
    wire signed [H:0]      c_b_lo, c_b_hi;
    wire signed [2*H+1:0]  c_ll, c_hh;
    wire                   c_negate;            // Subtracting
    wire        [2*D-1:0]  c_w0, c_w1, c_w2, c_w3; // The four numbers to add
    wire        [2*D-1:0]  c_s1, c_k1;          // w0 + w1 + w2 in carry-save form
    wire        [2*D-1:0]  c_s2, c_k2;          // ...and + w3
    wire        [D:0]      c_sum_lo;            // Low half of the add, with its carry out
    wire        [D:0]      c_sum_hi;            // High half; bit 0 only takes the carry in

    //-----------------------------------------------------------------------------------
    // Clock 1: half-width products
    //-----------------------------------------------------------------------------------
    assign c_a_lo = {1'b0, i_a[H-1:0]};
    assign c_b_lo = {1'b0, i_b[H-1:0]};
    assign c_a_hi = {i_signed & i_a[D-1], i_a[D-1:H]};
    assign c_b_hi = {i_signed & i_b[D-1], i_b[D-1:H]};
    assign c_ll   = c_a_lo * c_b_lo;
    assign c_hh   = c_a_hi * c_b_hi;

    //-----------------------------------------------------------------------------------
    // Clocks 2 and 3: add them up, with the accumulator
    //-----------------------------------------------------------------------------------
    assign c_negate = i_accumulate & i_subtract;
    assign c_w0  = {r_hh, r_ll};
    assign c_w1  = {{(D-H-2){r_lh[2*H+1]}}, r_lh, {H{1'b0}}};
    assign c_w2  = {{(D-H-2){r_hl[2*H+1]}}, r_hl, {H{1'b0}}};
    assign c_w3  = {2*D{i_accumulate}} & (i_acc ^ {2*D{c_negate}});
    assign c_s1  = c_w0 ^ c_w1 ^ c_w2;
    assign c_k1  = {(c_w0[2*D-2:0] & c_w1[2*D-2:0]) | (c_w0[2*D-2:0] & c_w2[2*D-2:0])
                    | (c_w1[2*D-2:0] & c_w2[2*D-2:0]), 1'b0};
    assign c_s2  = c_s1 ^ c_k1 ^ c_w3;
    assign c_k2  = {(c_s1[2*D-2:0] & c_k1[2*D-2:0]) | (c_s1[2*D-2:0] & c_w3[2*D-2:0])
                    | (c_k1[2*D-2:0] & c_w3[2*D-2:0]), 1'b0};

    assign c_sum_lo = {1'b0, c_s2[D-1:0]} + {1'b0, c_k2[D-1:0]};
    assign c_sum_hi = {r_hi_s, 1'b1} + {r_hi_k, r_carry};

    assign o_done   = r_done;
    assign o_result = r_result;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n || i_abort) begin
            r_sum  <= 1'b0;
            r_high <= 1'b0;
            r_done <= 1'b0;
        end
        else begin
            r_sum  <= i_start && !r_sum && !r_high && !r_done;
            r_high <= r_sum;
            r_done <= r_high;
        end
    end : CONTROL

    // Used only behind r_sum, r_high and r_done
    always_ff @(posedge i_clk) begin : DATA
        if (!i_rst_n) begin
            r_ll     <= '0;
            r_lh     <= '0;
            r_hl     <= '0;
            r_hh     <= '0;
            r_hi_s   <= '0;
            r_hi_k   <= '0;
            r_carry  <= 1'b0;
            r_result <= '0;
        end
        else begin
            if (i_start) begin
                r_ll <= c_ll[2*H-1:0];
                r_lh <= c_a_lo * c_b_hi;
                r_hl <= c_a_hi * c_b_lo;
                r_hh <= c_hh[2*H-1:0];
            end
            if (r_sum) begin
                r_result[D-1:0] <= c_sum_lo[D-1:0] ^ {D{c_negate}};
                r_carry         <= c_sum_lo[D];
                r_hi_s          <= c_s2[2*D-1:D];
                r_hi_k          <= c_k2[2*D-1:D];
            end
            if (r_high)
                r_result[2*D-1:D] <= c_sum_hi[D:1] ^ {D{c_negate}};
        end
    end : DATA

endmodule : alu_multiply
`default_nettype wire
