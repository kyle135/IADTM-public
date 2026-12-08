//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   newton_raphson_divide
// Modeling:    Combinational (Newton-Raphson reciprocal)
// Description: Newton-Raphson division. The divisor is normalized to d in [1/2, 1); the
//              reciprocal starts from 48/17 - 32/17 d (about 4 bits) and is refined with
//              r = r * (2 - d * r), which doubles the correct bits each step, until it has
//              more than D + 2. The quotient estimate is dividend * r, shifted back by the
//              normalization; it is never high and at most one low, and an exact correction
//              (r = x - q * d, then up to one decrement and two increments) gives the
//              integer quotient and remainder.
//
// Parameters:
//   D   — Input width in bits (default 32)
//   S   — Shift amount width = clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator)
//   signed_unsigned       — 0 = unsigned, 1 = signed
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//
// Notes:
//   Fixed point: W = D + 4 fraction bits. Iterations = number of doublings from
//   4 bits to D + 3 bits (2 for D = 8, 4 for D = 32, 5 for D = 64).
//   Uses multipliers: (D + W + 3)-bit products for the quotient estimate.
//   Verified against a bit-exact model: exhaustive for D = 4..10, 150,000 random
//   operand pairs each for D = 16, 32 and 64; the largest correction seen is +1.
//   Divide by zero returns all ones and the dividend as remainder.
//
// Date:        2026-06-10 (algorithm implemented 2026-12-08, FEAT-055)
//-----------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module newton_raphson_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D   = 32,               // Datapath width in bits
    parameter integer   S   = clog2(D)         // Shift amount width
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

    localparam integer W  = D + 4;              // reciprocal fraction bits
    localparam integer RW = W + 3;              // reciprocal register width

    // Doublings from about 4 correct bits to more than D + 2.
    function automatic integer iterations(input integer width);
        integer k, b;
        begin
            k = 0; b = 4;
            while (b < width + 3) begin b = b * 2; k = k + 1; end
            iterations = k;
        end
    endfunction
    localparam integer ITERS = iterations(D);

    localparam logic [RW-1:0] C1  = RW'(((RW+6)'(48) << W) / (RW+6)'(17));  // 48/17
    localparam logic [RW-1:0] C2  = RW'(((RW+6)'(32) << W) / (RW+6)'(17));  // 32/17
    localparam logic [RW-1:0] TWO = RW'(2) << W;                      // 2.0


    always_comb begin : DIVIDE_CORE
        automatic integer                     i;
        automatic integer                     k;
        automatic integer                     s;
        automatic logic                       found;
        automatic logic [D-1:0]               dn;              // normalized divisor (d * 2^D)
        automatic logic [RW-1:0]              r;               // reciprocal 1/d, W fraction bits
        automatic logic [RW-1:0]              e;               // 2 - d * r
        automatic logic [D+RW-1:0]            dr;              // d * r (product)
        automatic logic [2*RW-1:0]            re;              // r * e (product)
        automatic logic [D+RW-1:0]            xr;              // x * r (product)
        automatic logic [D+1:0]               q;               // quotient estimate
        automatic logic signed [2*D+5:0]      rem;             // x - q * divisor
        u_quotient  = '0;
        u_remainder = '0;
        dn = '0; r = '0; e = '0; dr = '0; re = '0; xr = '0; q = '0; rem = '0;
        // Normalize: shift the divisor left until its MSB is set.
        s     = 0;
        found = 1'b0;
        for (i = D - 1; i >= 0; i = i - 1) begin
            if (!found && !abs_divisor[i]) s = s + 1;
            else                          found = 1'b1;
        end
        dn = abs_divisor << s;

        // Initial approximation and Newton-Raphson refinement.
        dr = (D+RW)'(C2) * (D+RW)'(dn);
        r  = C1 - RW'(dr >> D);
        for (k = 0; k < ITERS; k = k + 1) begin
            dr = (D+RW)'(dn) * (D+RW)'(r);
            e  = TWO - RW'(dr >> D);
            re = (2*RW)'(r) * (2*RW)'(e);
            r  = RW'(re >> W);
        end

        // Quotient estimate: x / divisor = x * r / 2^(W + D - s).
        xr = (D+RW)'(abs_dividend) * (D+RW)'(r);
        q  = (D+2)'(xr >> (W + D - s));
        // Exact correction: the estimate is at most one low here (two allowed),
        // never high, so r = x - q*d is brought into [0, d).
        rem = $signed({1'b0, abs_dividend}) - $signed({1'b0, q}) * $signed({1'b0, abs_divisor});
        if (rem < 0) begin
            q   = q - 1'b1;
            rem = rem + $signed({1'b0, abs_divisor});
        end
        for (i = 0; i < 2; i = i + 1) begin
            if (rem >= $signed({1'b0, abs_divisor})) begin
                q   = q + 1'b1;
                rem = rem - $signed({1'b0, abs_divisor});
            end
        end

        if (abs_divisor == '0) begin
            u_quotient  = {D{1'b1}};
            u_remainder = abs_dividend;
        end else begin
            u_quotient  = q[D-1:0];
            u_remainder = rem[D-1:0];
        end
    end : DIVIDE_CORE

    //-------------------------------------------------------------------------
    // Result assembly
    //-------------------------------------------------------------------------
    assign o_quotient  = quotient_sign ? (~u_quotient  + 1'b1) : u_quotient;
    assign o_remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule : newton_raphson_divide
`default_nettype wire
