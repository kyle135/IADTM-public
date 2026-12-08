//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        alu_divide.sv
//  Module:      alu_divide
//  Description:
//      Iterative restoring divider for DIV and DIVU: one quotient bit per clock, so a
//      divide takes D + 2 clocks from i_start to o_done (34 for D = 32), the same order
//      as the R2000/R3000. The core holds a divide in EX until o_done and writes Hi
//      (remainder) and Lo (quotient) on that cycle. Signed operands are divided as
//      magnitudes; the quotient is negated when the signs differ and the remainder
//      takes the dividend's sign. A zero divisor gives a quotient magnitude of all
//      ones and the dividend as the remainder, as the combinational divider it
//      replaces did; MIPS leaves that result undefined.
//
//  Date:        2026-11-18
//---------------------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module alu_divide
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D = 32,              // Data path width in bits
    parameter integer      N = clog2(D + 1)     // Iteration counter width (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Core clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_start,              // Load operands and begin (ignored if busy)
    input  wire           i_abort,              // Drop the divide in progress (exception)
    input  wire           i_signed,             // 1 = DIV (signed), 0 = DIVU
    input  wire [D-1:0]   i_dividend,           // GPR[rs]
    input  wire [D-1:0]   i_divisor,            // GPR[rt]
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_busy,               // A divide is loaded or iterating
    output logic          o_done,               // Result valid this cycle (one pulse)
    output logic [D-1:0]  o_quotient,           // Lo
    output logic [D-1:0]  o_remainder           // Hi
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [N-1:0] ITERATIONS = D;      // One quotient bit per clock (D fits in N bits)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    reg            r_busy;              // Divide in progress
    reg  [N-1:0]   r_count;             // Quotient bits still to produce
    reg  [D-1:0]   r_remainder;         // Partial remainder (magnitude)
    reg  [D-1:0]   r_quotient;          // Dividend bits shift out, quotient bits shift in
    reg  [D-1:0]   r_divisor;           // Divisor magnitude
    reg            r_negate_quotient;   // Signed divide with operands of opposite sign
    reg            r_negate_remainder;  // Signed divide with a negative dividend

    // Combinational signals
    logic          c_dividend_negative; // Dividend is negative and the divide is signed
    logic          c_divisor_negative;  // Divisor is negative and the divide is signed
    logic [D:0]    c_shifted;           // Partial remainder with the next dividend bit
    logic [D:0]    c_trial;             // c_shifted minus the divisor
    logic          c_fits;              // Divisor fits: this quotient bit is 1

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_dividend_negative = i_signed & i_dividend[D-1];
    assign c_divisor_negative  = i_signed & i_divisor[D-1];

    assign c_shifted = {r_remainder, r_quotient[D-1]};
    assign c_trial   = c_shifted - {1'b0, r_divisor};
    // c_shifted[D] set means c_shifted >= 2^D, larger than any divisor. That happens only
    // for a zero divisor, where the partial remainder collects the whole dividend.
    assign c_fits    = c_shifted[D] | ~c_trial[D];

    assign o_busy      = r_busy;
    assign o_done      = r_busy && (r_count == '0);
    assign o_quotient  = r_negate_quotient  ? (~r_quotient  + 1'b1) : r_quotient;
    assign o_remainder = r_negate_remainder ? (~r_remainder + 1'b1) : r_remainder;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : DIVIDE
        if (!i_rst_n) begin
            r_busy             <= 1'b0;
            r_count            <= '0;
            r_remainder        <= '0;
            r_quotient         <= '0;
            r_divisor          <= '0;
            r_negate_quotient  <= 1'b0;
            r_negate_remainder <= 1'b0;
        end
        else if (i_abort || o_done) begin
            r_busy             <= 1'b0;
        end
        else if (r_busy) begin
            r_count            <= r_count - 1'b1;
            r_remainder        <= c_fits ? c_trial[D-1:0] : c_shifted[D-1:0];
            r_quotient         <= {r_quotient[D-2:0], c_fits};
        end
        else if (i_start) begin
            r_busy             <= 1'b1;
            r_count            <= ITERATIONS;
            r_remainder        <= '0;
            r_quotient         <= c_dividend_negative ? (~i_dividend + 1'b1) : i_dividend;
            r_divisor          <= c_divisor_negative  ? (~i_divisor  + 1'b1) : i_divisor;
            r_negate_quotient  <= c_dividend_negative ^ c_divisor_negative;
            r_negate_remainder <= c_dividend_negative;
        end
    end : DIVIDE

endmodule : alu_divide
`default_nettype wire
