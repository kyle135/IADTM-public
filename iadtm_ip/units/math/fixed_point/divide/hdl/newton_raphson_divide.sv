//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   newton_raphson_divide
// Modeling:    Combinational (fixed-point approximation)
// Description: Newton-Raphson reciprocal approximation followed by multiplication.
//              Computes: quotient ≈ dividend * (1/divisor)
//              Iteration: x_{n+1} = x_n * (2 - divisor * x_n)
//
//              Convergence: ~5-6 iterations achieve 32-bit precision
//              Latency: Much lower than sequential division (depth of 5-6 multiplies)
//              Throughput: Can pipeline multiplies for sustained throughput
//
// Parameters:
//   D   — Input width in bits (default 32)
//   S   — Shift amount width = $clog2(D)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator)
//   signed_unsigned       — 0 = unsigned, 1 = signed
//   quotient [D-1:0]      — Quotient output (approx)
//   remainder [D-1:0]     — Remainder output (approx)
//
// Notes:
//   - Divisor must be != 0; caller must handle edge cases
//   - Fixed number of iterations (6) for simplicity; production would allow parameterization
//   - Uses full-precision intermediate results (2*D bits)
//   - Remainder computed as: dividend - (quotient * divisor)
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype wire
module newton_raphson_divide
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
    output wire [D-1:0] quotient,                // Quotient (approximated)
    output wire [D-1:0] remainder               // Remainder (approximated)
);

    //-------------------------------------------------------------------------
    // Internal Signals
    //-------------------------------------------------------------------------
    wire signed [D-1:0] abs_dividend;
    wire signed [D-1:0] abs_divisor;
    logic [D-1:0]        u_quotient;
    logic [D-1:0]        u_remainder;
    wire                dividend_sign;
    wire                divisor_sign;
    wire                quotient_sign;

    //-------------------------------------------------------------------------
    // Newton-Raphson Reciprocal Approximation
    // x_{n+1} = x_n * (2 - d * x_n), where d is normalized divisor
    //
    // For hardware: normalize divisor to [0.5, 1.0), do iterations, then denormalize
    //-------------------------------------------------------------------------

    always_comb begin
        reg [D-1:0]       divisor_u;
        reg signed [2*D-1:0] x, x_next;
        reg signed [2*D-1:0] two_minus_dx;
        reg signed [2*D-1:0] divisor_scaled;
        integer           iter, shift_amt;
        reg signed [2*D-1:0] temp_quo, temp_rem;
        
        divisor_u = abs_divisor;

        // Step 1: Normalization - shift divisor into [0.5, 1.0) range
        shift_amt = 0;
        for (iter = D - 1; iter >= 0; iter = iter - 1) begin
            if (iter >= 0 && !divisor_u[iter] && shift_amt < D) begin
                shift_amt = shift_amt + 1;
            end
        end

        divisor_scaled = divisor_u << shift_amt;

        // Step 2: Initial reciprocal estimate (using lookup table approximation)
        x = (48 << (D - 2)) - ((32 << (D - 2)) * (divisor_scaled >> (D - 2)));
        x = x >> (D - 2);

        // Step 3: Newton-Raphson iterations (6 iterations for 32-bit precision)
        for (iter = 0; iter < 6; iter = iter + 1) begin
            // x_{n+1} = x_n * (2 - divisor_scaled * x_n)
            temp_quo = divisor_scaled * x;
            two_minus_dx = (2 << D) - (temp_quo >> D);
            x_next = x * two_minus_dx;
            x = x_next >> D;
        end

        // Step 4: Denormalization and final quotient
        temp_quo = abs_dividend * x;
        u_quotient = temp_quo >> D;

        // Step 5: Remainder = dividend - quotient * divisor
        temp_rem = abs_dividend - (u_quotient * abs_divisor);
        u_remainder = temp_rem[D-1:0];
    end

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
