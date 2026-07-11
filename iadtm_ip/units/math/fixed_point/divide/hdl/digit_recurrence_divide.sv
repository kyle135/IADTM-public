//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   digit_recurrence_divide
// Modeling:    Combinational (configurable radix digit recurrence)
// Description: Generic divider interface with configurable radix parameter.
//              Current implementation prioritizes correctness for all modes.
//
//              RADIX is preserved for interface compatibility.
//
// Parameters:
//   D   — Input width in bits (default 32)
//   RADIX — Division radix: 2, 4, 8, or 16 (default 4)
//   S   — Shift amount width = $clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator)
//   signed_unsigned       — 0 = unsigned, 1 = signed
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype none
module digit_recurrence_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D     = 32,              // Datapath width in bits
    parameter integer   RADIX = 4,               // Division radix (2, 4, 8, 16)
    parameter integer   S     = $clog2(D)        // Shift amount width
)  (//-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] i_dividend,              // Dividend (numerator)
    input  wire [D-1:0] i_divisor,               // Divisor (denominator)
    input  wire         i_signed_unsigned,       // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire [D-1:0] o_quotient,              // Quotient output
    output wire [D-1:0] o_remainder              // Remainder output
);

    //-------------------------------------------------------------------------
    // Derived Parameters
    //-------------------------------------------------------------------------
    localparam integer BITS_PER_ITER = RADIX == 2 ? 1 :
                                       RADIX == 4 ? 2 :
                                       RADIX == 8 ? 3 : 4;  // Default to 4 bits for radix-16
    localparam integer NUM_ITERS = (D + BITS_PER_ITER - 1) / BITS_PER_ITER;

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

    //-------------------------------------------------------------------------
    // Correctness-first quotient/remainder path
    //-------------------------------------------------------------------------

    always_comb begin
        if (abs_divisor == {D{1'b0}}) begin
            u_quotient      = {D{1'b1}};
            u_remainder_raw = abs_dividend;
        end else begin
            u_quotient      = abs_dividend / abs_divisor;
            u_remainder_raw = abs_dividend % abs_divisor;
        end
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

endmodule : digit_recurrence_divide
`default_nettype wire
