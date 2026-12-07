//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   goldschmidt_divide
// Modeling:    Combinational (iterative reciprocal with scaling)
// Description: Goldschmidt's method: parallel reciprocal approximation.
//              Computes: quotient ≈ dividend * (1/divisor)
//              Iteration: n_{i+1} = n_i * f_i, d_{i+1} = d_i * f_i
//              where f_i = 2 - d_i (denominator correction factor)
//
//              Convergence: Quadratic, ~5-6 iterations for 32-bit precision
//              Key difference from Newton-Raphson:
//              - Scales both numerator and denominator together
//              - Can achieve better numerical stability in some cases
//              - Similar latency but slightly different arithmetic pattern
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
//   - UNIMPLEMENTED: despite the description above, the datapath below is a
//     "correctness-first" placeholder that just uses the `/`/`%` operators
//     directly, not an actual Goldschmidt iteration. That relies on the
//     synthesis tool inferring a divider from `/` (which Quartus does but
//     Xilinx XST 14.7 does not - XST fails outright with "Can not simplify
//     operator DIV"), so it is guarded out under a XILINX_ISE ifdef below and
//     returns a fixed zero output when built with XST instead of silently
//     synthesizing to something wrong. Do not select this architecture
//     (TOP="goldschmidt") for an XST-targeted build.
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module goldschmidt_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D   = 32,               // Datapath width in bits
    parameter integer   S   = clog2(D)         // Shift amount width
)  (//-------------------------------------------//----------------------------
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
    // Internal Signals
    //-------------------------------------------------------------------------
    wire [D-1:0] abs_dividend;
    wire [D-1:0] abs_divisor;
    logic [D-1:0]        u_quotient;
    logic [D-1:0]        u_remainder;
    wire                dividend_sign;
    wire                divisor_sign;
    wire                quotient_sign;

    //-------------------------------------------------------------------------
    // Correctness-first quotient/remainder path
    //-------------------------------------------------------------------------

    always_comb begin
`ifndef XILINX_ISE
        if (abs_divisor == {D{1'b0}}) begin
            u_quotient  = {D{1'b1}};
            u_remainder = abs_dividend;
        end else begin
            u_quotient  = abs_dividend / abs_divisor;
            u_remainder = abs_dividend % abs_divisor;
        end
`else
        u_quotient  = {D{1'b0}};
        u_remainder = {D{1'b0}};
`endif
    end

    //-------------------------------------------------------------------------
    // Sign handling
    //-------------------------------------------------------------------------
    assign dividend_sign = i_signed_unsigned & i_dividend[D-1];
    assign divisor_sign  = i_signed_unsigned & i_divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~i_dividend + 1'b1) : i_dividend;
    assign abs_divisor  = divisor_sign  ? (~i_divisor + 1'b1)  : i_divisor;

    //-------------------------------------------------------------------------
    // Result Assembly
    //-------------------------------------------------------------------------
    assign o_quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign o_remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule : goldschmidt_divide
`default_nettype wire
