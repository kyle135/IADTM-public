//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   radix4_srt_divide
// Modeling:    Combinational (SRT with radix-4)
// Description: Radix-4 SRT (Sweeney, Robertson, Tocher) division.
//              Generates 2 quotient bits per iteration using a lookup table.
//              D/2 iterations needed for D-bit result (vs D iterations for radix-2).
//
//              Quotient digit set: {-2, -1, 0, +1, +2} (redundant, non-unique)
//              Divisor range typically normalized to [0.5, 1.0) for hardware efficiency.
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
//   remainder [D-1:0]     — Remainder output
//
// Notes:
//   - SRT quotient digit selection is based on partial remainder and divisor
//   - This module assumes divisor is pre-normalized (practical implementation requires normalization stage)
//   - For simplicity, shown with basic lookup; production uses specialized comparators
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype none
module radix4_srt_divide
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
    logic [D-1:0] u_quotient;
    logic [D-1:0] u_remainder_raw;
    wire [D-1:0] u_remainder;
    wire         dividend_sign;
    wire         divisor_sign;
    wire         quotient_sign;
    localparam integer ITER_COUNT = (D + 1) / 2;

    //-------------------------------------------------------------------------
    // Radix-4 SRT Division
    // Process 2 bits per iteration using SRT quotient digit selection table
    //-------------------------------------------------------------------------

    always_comb begin
        reg signed [D+2:0] temp_remainder;
        reg [D-1:0]        temp_quotient;
        reg [1:0]          digit;
        integer            j, k;

        temp_quotient  = '0;
        temp_remainder = {{(D+3-1){1'b0}}, 1'b0};

        for (j = 0; j < ITER_COUNT; j = j + 1) begin
            // Shift left by 2 (radix-4), bring in 2 dividend bits
            temp_remainder = temp_remainder << 2;
            for (k = 0; k < 2; k = k + 1) begin
                if (D - 1 - (2 * j + k) >= 0) begin
                    temp_remainder = {temp_remainder[D+1:0], abs_dividend[D - 1 - (2 * j + k)]};
                end
            end

            // SRT digit selection: choose digit from {-2, -1, 0, 1, 2}
            // Based on high bits of remainder and divisor
            // Simplified: use comparison thresholds
            if (temp_remainder >= 3 * abs_divisor) begin
                digit = 2'b10;  // digit = 2
                temp_remainder = temp_remainder - 2 * abs_divisor;
            end else if (temp_remainder >= abs_divisor) begin
                digit = 2'b01;  // digit = 1
                temp_remainder = temp_remainder - abs_divisor;
            end else if (temp_remainder >= -abs_divisor) begin
                digit = 2'b00;  // digit = 0
            end else if (temp_remainder >= -3 * abs_divisor) begin
                digit = 2'b11;  // digit = -1 (represented as 3 in 2-bit)
                temp_remainder = temp_remainder + abs_divisor;
            end else begin
                digit = 2'b10;  // digit = -2 (represented as 2 in 2-bit, interpreted as -2)
                temp_remainder = temp_remainder + 2 * abs_divisor;
            end

            // Shift quotient left and insert new digit
            if (j > 0) temp_quotient = temp_quotient << 2;
            temp_quotient[D-1 : D-2] = digit;
        end

        u_quotient  = temp_quotient;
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

endmodule : radix4_srt_divide
`default_nettype wire
