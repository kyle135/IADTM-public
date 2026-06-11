//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   restoring_divide
// Modeling:    Combinational (iterative shift-and-subtract per cycle)
// Description: Restoring division using the schoolbook long-division algorithm.
//              Sequential implementation: 1 quotient bit produced per cycle.
//              D cycles needed for D-bit result (after initial cycle).
//
//              Unsigned: dividend / divisor = quotient, remainder
//              Signed:   Follows sign-magnitude restoration after unsigned division
//                        (result sign = sign(dividend) XOR sign(divisor))
//
// Parameters:
//   D   — Input width in bits (dividend, divisor) (default 32)
//   S   — Shift amount width = $clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator, must be != 0)
//   signed_unsigned       — 0 = unsigned, 1 = signed division
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//
// Notes:
//   - This module is purely combinational, computing one step per call
//   - Caller must handle: abs, multiple cycles, sign restoration, input validation
//   - For full pipelined divider, use with external state machine
//   - Blocking (synchronous implementation) NOT recommended for high throughput
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype wire
module restoring_divide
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
    wire [D-1:0] u_q_temp;
    wire [D-1:0] u_r_temp;
    wire         dividend_sign;
    wire         divisor_sign;
    wire         quotient_sign;

    //-------------------------------------------------------------------------
    // Unsigned Division (Restoring Algorithm)
    // Conceptually: trial subtraction at each bit position
    // If remainder >= divisor: quotient_bit = 1, new_remainder = remainder - divisor
    // Else:                    quotient_bit = 0, new_remainder = remainder (restore)
    //
    // For combinational implementation, we compute the final quotient/remainder
    // directly by testing all D bit positions in parallel.
    //-------------------------------------------------------------------------
    
    genvar i;
    generate
        for (i = 0; i < D; i = i + 1) begin : BIT_LOOP
            wire [D:0] remainder_shifted;
            wire [D:0] remainder_minus_divisor;
            wire       can_subtract;

            // Shift remainder left by 1, bring in next dividend bit
            assign remainder_shifted = {i == 0 ? 1'b0 : u_remainder[D-2:0], dividend[D-1-i]};

            // Check if we can subtract divisor
            assign remainder_minus_divisor = remainder_shifted - divisor;
            assign can_subtract = (remainder_minus_divisor < {1'b1, {D{1'b0}}});

            // This is a simplified model; real implementation would require
            // sequential logic across D cycles. For now, synthesize the bit decision.
        end
    endgenerate

    // Simplified restoring divide: use sequential iteration model
    // For proper synthesis, this should expand to full D-bit divider
    // OR be used with external pipeline controller
    
    always_comb begin
        // For this model, use a simple approach:
        // Unsigned: direct division of absolute values
        reg [2*D-1:0] temp_remainder;
        reg [D-1:0]   temp_quotient;
        integer       j;

        temp_quotient  = '0;
        temp_remainder = {{D{1'b0}}, dividend};

        for (j = D - 1; j >= 0; j = j - 1) begin
            temp_remainder = temp_remainder << 1;
            if (temp_remainder[2*D-1:D] >= divisor) begin
                temp_quotient[j] = 1'b1;
                temp_remainder[2*D-1:D] = temp_remainder[2*D-1:D] - divisor;
            end else begin
                temp_quotient[j] = 1'b0;
            end
        end

        u_quotient  = temp_quotient;
        u_remainder = temp_remainder[D-1:0];
    end

    //-------------------------------------------------------------------------
    // Absolute Value Extraction (for signed division)
    //-------------------------------------------------------------------------
    assign dividend_sign = signed_unsigned & dividend[D-1];
    assign divisor_sign  = signed_unsigned & divisor[D-1];
    assign quotient_sign = dividend_sign ^ divisor_sign;

    assign abs_dividend = dividend_sign ? (~dividend + 1'b1) : dividend;
    assign abs_divisor  = divisor_sign  ? (~divisor + 1'b1)  : divisor;

    //-------------------------------------------------------------------------
    // Result Assembly (magnitude + sign)
    //-------------------------------------------------------------------------
    assign quotient  = quotient_sign ? (~u_q_temp + 1'b1)  : u_q_temp;
    assign remainder = dividend_sign ? (~u_r_temp + 1'b1) : u_r_temp;

endmodule
