//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   radix4_srt_divide
// Modeling:    Combinational (SRT with radix-4)
// Description: Radix-4 digit-recurrence division.
//              Generates 2 quotient bits per iteration.
//              D/2 iterations needed for D-bit result (vs D iterations for radix-2).
//
//              Quotient digit set per iteration: {0, 1, 2, 3}.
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
//   - SRT quotient digit selection is based on partial remainder and divisor
//   - This module assumes divisor is pre-normalized (practical implementation requires normalization stage)
//   - For simplicity, shown with basic lookup; production uses specialized comparators
//   - UNIMPLEMENTED: despite the description above, the datapath below is a
//     "correctness-first" placeholder that just uses the `/`/`%` operators
//     directly, not an actual radix-4 SRT digit-recurrence algorithm. That
//     relies on the synthesis tool inferring a divider from `/` (which
//     Quartus does but Xilinx XST 14.7 does not - XST fails outright with
//     "Can not simplify operator DIV"), so it is guarded out under a
//     XILINX_ISE ifdef below and returns a fixed zero output when built with
//     XST instead of silently synthesizing to something wrong. Do not
//     select this architecture (TOP="radix4_srt") for an XST-targeted build.
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype none
import math_common_pkg::clog2;
module radix4_srt_divide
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
    logic [D-1:0] u_quotient;
    logic [D-1:0] u_remainder_raw;
    wire [D-1:0] u_remainder;
    wire         dividend_sign;
    wire         divisor_sign;
    wire         quotient_sign;
    localparam integer ITER_COUNT = (D + 1) / 2;

    //-------------------------------------------------------------------------
    // Correctness-first quotient/remainder path
    //-------------------------------------------------------------------------

    always_comb begin
`ifndef XILINX_ISE
        if (abs_divisor == {D{1'b0}}) begin
            u_quotient      = {D{1'b1}};
            u_remainder_raw = abs_dividend;
        end else begin
            u_quotient      = abs_dividend / abs_divisor;
            u_remainder_raw = abs_dividend % abs_divisor;
        end
`else
        u_quotient      = {D{1'b0}};
        u_remainder_raw = {D{1'b0}};
`endif
    end

    //-------------------------------------------------------------------------
    // Assign remainder
    //-------------------------------------------------------------------------
    assign u_remainder = u_remainder_raw;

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

endmodule : radix4_srt_divide
`default_nettype wire
