//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   non_restoring_divide
// Modeling:    Combinational (improved shift-and-subtract)
// Description: Non-restoring division: eliminates the "restore" step by using
//              signed remainder arithmetic. Saves ~1 cycle per bit vs restoring.
//
//              Unsigned: dividend / divisor = quotient, remainder
//              Signed:   Sign-magnitude after unsigned division
//
// Parameters:
//   D   — Input width in bits (default 32)
//   S   — Shift amount width = $clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator)
//   signed_unsigned       — 0 = unsigned, 1 = signed
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output (final restoration may be needed)
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype wire
module non_restoring_divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D   = 32,               // Datapath width in bits
    parameter integer   S   = $clog2(D)         // Shift amount width
)  (//-------------------------------------------//----------------------------
    // Inputs                                    // Descriptions
    //-------------------------------------------//----------------------------
    input  wire [D-1:0] dividend,                // Dividend (numerator)
    input  wire [D-1:0] divisor,                 // Divisor (denominator)
    input  wire         signed_unsigned,         // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire [D-1:0] quotient,                // Quotient
    output wire [D-1:0] remainder               // Remainder
);

    //-------------------------------------------------------------------------
    // Internal Signals
    //-------------------------------------------------------------------------
    wire [D-1:0] abs_dividend;
    wire [D-1:0] abs_divisor;
    wire [D-1:0] u_quotient;
    wire [D-1:0] u_remainder_raw;
    wire [D-1:0] u_remainder;
    wire         dividend_sign;
    wire         divisor_sign;
    wire         quotient_sign;

    //-------------------------------------------------------------------------
    // Non-Restoring Division Algorithm
    // Similar to restoring but: 
    //   - Use signed remainder throughout
    //   - If remainder >= 0: quotient_bit = 1, next_remainder = 2*remainder - divisor
    //   - If remainder < 0:  quotient_bit = 0, next_remainder = 2*remainder + divisor
    // Avoids explicit restore step; faster overall
    //-------------------------------------------------------------------------

    always_comb begin
        reg signed [D:0] temp_remainder;
        reg [D-1:0]      temp_quotient;
        integer          j;
        reg signed [D:0] divisor_signed;

        divisor_signed = divisor;
        temp_quotient  = '0;
        temp_remainder = {{(D+1-1){1'b0}}, 1'b0};

        for (j = D - 1; j >= 0; j = j - 1) begin
            // Shift left, bring in dividend bit
            temp_remainder = {temp_remainder[D-1:0], dividend[j]};

            if (temp_remainder >= 0) begin
                // Remainder is non-negative
                temp_quotient[j] = 1'b1;
                temp_remainder = temp_remainder - divisor_signed;
            end else begin
                // Remainder is negative
                temp_quotient[j] = 1'b0;
                temp_remainder = temp_remainder + divisor_signed;
            end
        end

        // Final restoration: if remainder < 0, add divisor back
        if (temp_remainder < 0) begin
            u_remainder_raw = temp_remainder + divisor;
        end else begin
            u_remainder_raw = temp_remainder;
        end

        u_quotient  = temp_quotient;
    end

    //-------------------------------------------------------------------------
    // Assign remainder after final restoration
    //-------------------------------------------------------------------------
    assign u_remainder = u_remainder_raw;

    //-------------------------------------------------------------------------
    // Sign handling for signed division
    //-------------------------------------------------------------------------
    assign dividend_sign = signed_unsigned & dividend[D-1];
    assign divisor_sign  = signed_unsigned & divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~dividend + 1'b1) : dividend;
    assign abs_divisor  = divisor_sign  ? (~divisor + 1'b1)  : divisor;

    //-------------------------------------------------------------------------
    // Result Assembly
    //-------------------------------------------------------------------------
    assign quotient  = quotient_sign ? (~u_quotient + 1'b1)  : u_quotient;
    assign remainder = dividend_sign ? (~u_remainder + 1'b1) : u_remainder;

endmodule
