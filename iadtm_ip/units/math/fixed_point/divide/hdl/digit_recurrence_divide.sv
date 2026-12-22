//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// IP Name:     fixed_point_arithmetic
// Unit Name:   digit_recurrence_divide
// Modeling:    Combinational (radix-2^b digit recurrence)
// Description: Radix-RADIX digit-recurrence (long) division with the non-redundant digit
//              set {0 .. RADIX-1}: each step shifts in log2(RADIX) dividend bits and picks
//              the largest digit k with k * divisor <= partial remainder, comparing against
//              all RADIX - 1 multiples at once, so ceil(D / log2(RADIX)) steps give the
//              quotient. RADIX = 2 is restoring division; larger radices trade wider
//              comparisons for fewer steps.
//
// Parameters:
//   D     — Input width in bits (default 32)
//   RADIX — Division radix, a power of two (default 4)
//   S     — Shift amount width = clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator)
//   signed_unsigned       — 0 = unsigned, 1 = signed
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//
// Notes:
//   RADIX must be a power of two (2, 4, 8, 16, ...).
//   Verified against a bit-exact model: exhaustive for D = 4..10 at radix 2, 4,
//   8 and 16.
//   Divide by zero returns all ones and the dividend as remainder.
//
// Date:        2026-06-10 (algorithm implemented 2026-12-08, FEAT-055)
//-----------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module digit_recurrence_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D     = 32,              // Datapath width in bits
    parameter integer   RADIX = 4,               // Division radix (a power of two)
    parameter integer   S     = clog2(D)        // Shift amount width
)  (
    //-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] i_dividend,              // Dividend (numerator)
    input  wire [D-1:0] i_divisor,               // Divisor (denominator)
    input  wire         i_signed_unsigned,       // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire [D-1:0] o_quotient,              // Quotient
    output wire [D-1:0] o_remainder              // Remainder
);
    //-------------------------------------------------------------------------
    // Sign handling: the core divides magnitudes
    //-------------------------------------------------------------------------
    wire         dividend_sign = i_signed_unsigned & i_dividend[D-1];
    wire         divisor_sign  = i_signed_unsigned & i_divisor[D-1];
    wire         quotient_sign = dividend_sign ^ divisor_sign;
    wire [D-1:0] abs_dividend  = dividend_sign ? (~i_dividend + 1'b1) : i_dividend;
    wire [D-1:0] abs_divisor   = divisor_sign  ? (~i_divisor  + 1'b1) : i_divisor;
    logic [D-1:0] u_quotient;
    logic [D-1:0] u_remainder;

    localparam integer B  = clog2(RADIX);        // bits per digit
    localparam integer N  = (D + B - 1) / B;     // steps
    localparam integer XW = N * B;               // dividend width, padded to whole digits
    localparam integer RW = D + B;               // partial remainder width

`ifndef ALTERA_RESERVED_QIS // Quartus 18.0 has no elaboration system tasks
    if ((1 << B) != RADIX || RADIX < 2) begin : gen_bad_radix
        $error("digit_recurrence_divide: RADIX must be a power of two, at least 2");
    end
`endif


    always_comb begin : DIVIDE_CORE
        automatic integer          j;
        automatic integer          c;
        automatic logic [XW-1:0]   x;
        automatic logic [RW-1:0]   r;
        automatic logic [RW-1:0]   m;                           // c * divisor
        automatic logic [B-1:0]    digit;
        automatic logic [RW-1:0]   sub;
        automatic logic [XW-1:0]   q;
        u_quotient  = '0;
        u_remainder = '0;
        x = XW'(abs_dividend);
        r = '0; m = '0; digit = '0; sub = '0; q = '0;
        for (j = 0; j < N; j = j + 1) begin
            r     = (r << B) | RW'((x >> (B * (N - 1 - j))) & XW'(RADIX - 1));
            digit = '0;
            sub   = '0;
            for (c = RADIX - 1; c >= 1; c = c - 1) begin
                m = RW'(c) * RW'(abs_divisor);
                if (digit == '0 && m <= r) begin
                    digit = B'(c);
                    sub   = m;
                end
            end
            r = r - sub;
            q = (q << B) | XW'(digit);
        end
        if (abs_divisor == '0) begin
            u_quotient  = {D{1'b1}};
            u_remainder = abs_dividend;
        end else begin
            u_quotient  = q[D-1:0];
            u_remainder = r[D-1:0];
        end
    end : DIVIDE_CORE

    //-------------------------------------------------------------------------
    // Result assembly
    //-------------------------------------------------------------------------
    assign o_quotient  = quotient_sign ? (~u_quotient  + 1'b1) : u_quotient;
    assign o_remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule : digit_recurrence_divide
`default_nettype wire
