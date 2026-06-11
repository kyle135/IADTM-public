//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   digit_recurrence_divide
// Modeling:    Combinational (configurable radix digit recurrence)
// Description: Generic digit recurrence division with configurable radix.
//              Generalizes radix-2 (restoring), radix-4 (SRT), etc.
//
//              Radix R: generates log₂(R) quotient bits per iteration
//              D / log₂(R) iterations needed for D-bit result
//              Quotient digit set: {-(R-1)/2, ..., -1, 0, 1, ..., (R-1)/2}
//              (redundant set allows for efficient comparators)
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
`default_nettype wire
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
    input  wire [D-1:0] dividend,                // Dividend (numerator)
    input  wire [D-1:0] divisor,                 // Divisor (denominator)
    input  wire         signed_unsigned,         // 0 = unsigned, 1 = signed
    //-------------------------------------------//----------------------------
    // Outputs                                   // Descriptions
    //-------------------------------------------//----------------------------
    output wire [D-1:0] quotient,                // Quotient output
    output wire [D-1:0] remainder               // Remainder output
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
    // Digit Recurrence Division with Configurable Radix
    //-------------------------------------------------------------------------

    always_comb begin
        reg signed [D+4:0] temp_remainder;
        reg [D-1:0]        temp_quotient;
        reg [3:0]          digit;
        integer            iter, bit_idx;
        integer            bits_to_process;

        temp_quotient  = '0;
        temp_remainder = '0;

        for (iter = 0; iter < NUM_ITERS; iter = iter + 1) begin
            // Shift remainder left by BITS_PER_ITER positions
            temp_remainder = temp_remainder << BITS_PER_ITER;

            // Bring in BITS_PER_ITER dividend bits
            bits_to_process = (iter == NUM_ITERS - 1) ? 
                              ((D % BITS_PER_ITER == 0) ? BITS_PER_ITER : (D % BITS_PER_ITER)) :
                              BITS_PER_ITER;

            for (bit_idx = 0; bit_idx < BITS_PER_ITER; bit_idx = bit_idx + 1) begin
                if (bit_idx < bits_to_process) begin
                    if (D - 1 - (iter * BITS_PER_ITER + bit_idx) >= 0) begin
                        temp_remainder = {temp_remainder[D+2:0], abs_dividend[D - 1 - (iter * BITS_PER_ITER + bit_idx)]};
                    end else begin
                        temp_remainder = {temp_remainder[D+2:0], 1'b0};
                    end
                end
            end

            // Digit selection based on radix
            // Simplified: use signed comparison with thresholds
            digit = 0;
            if (temp_remainder >= (RADIX - 1) / 2 * abs_divisor) begin
                digit = (RADIX - 1) / 2;
                temp_remainder = temp_remainder - ((RADIX - 1) / 2) * abs_divisor;
            end else if (temp_remainder >= abs_divisor) begin
                digit = 1;
                temp_remainder = temp_remainder - abs_divisor;
            end else if (temp_remainder >= -abs_divisor) begin
                digit = 0;
            end else if (temp_remainder >= -((RADIX - 1) / 2) * abs_divisor) begin
                digit = -1;
                temp_remainder = temp_remainder + abs_divisor;
            end else begin
                digit = -((RADIX - 1) / 2);
                temp_remainder = temp_remainder + ((RADIX - 1) / 2) * abs_divisor;
            end

            // Shift quotient left and append digit
            if (iter > 0) temp_quotient = temp_quotient << BITS_PER_ITER;
            temp_quotient[BITS_PER_ITER-1:0] = digit[BITS_PER_ITER-1:0];
        end

        u_quotient = temp_quotient;
        u_remainder_raw = temp_remainder[D-1:0];
    end

    //-------------------------------------------------------------------------
    // Assign remainder
    //-------------------------------------------------------------------------
    assign u_remainder = u_remainder_raw;

    //-------------------------------------------------------------------------
    // Sign handling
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
