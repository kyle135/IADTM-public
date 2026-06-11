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
module goldschmidt_divide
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
    wire signed [D-1:0] abs_dividend;
    wire signed [D-1:0] abs_divisor;
    logic [D-1:0]        u_quotient;
    logic [D-1:0]        u_remainder;
    wire                dividend_sign;
    wire                divisor_sign;
    wire                quotient_sign;

    //-------------------------------------------------------------------------
    // Goldschmidt's Method for Division
    // Maintains both numerator and denominator, scaling toward (1/1)
    //
    // Iteration: n_{i+1} = n_i * f_i, d_{i+1} = d_i * f_i
    // where f_i = 2 - d_i (when d_i is normalized to [0.5, 1.0))
    //
    // At convergence: n_∞ ≈ quotient, d_∞ ≈ 1
    //-------------------------------------------------------------------------

    always_comb begin
        reg signed [2*D-1:0] numerator, denominator;
        reg signed [2*D-1:0] f_factor;
        reg signed [2*D-1:0] num_next, denom_next;
        reg [2*D-1:0]        temp_rem;
        integer           iter, shift_amt;
        reg               denom_is_zero;

        numerator   = {{D{1'b0}}, abs_dividend};
        denominator = {{D{1'b0}}, abs_divisor};
        temp_rem    = {2*D{1'b0}};

        // Check for zero divisor
        denom_is_zero = (abs_divisor == 0);

        // Step 1: Normalize denominator to [0.5, 1.0) range
        shift_amt = 0;
        for (iter = D - 1; iter >= 0; iter = iter - 1) begin
            if (iter >= 0 && !abs_divisor[iter] && shift_amt < D) begin
                shift_amt = shift_amt + 1;
            end
        end

        numerator   = numerator << shift_amt;
        denominator = denominator << shift_amt;

        // Step 2: Goldschmidt iterations (6 for 32-bit precision)
        for (iter = 0; iter < 6; iter = iter + 1) begin
            // f_i = 2 - d_i
            f_factor = (2 << D) - denominator;

            // n_{i+1} = n_i * f_i
            num_next = (numerator * f_factor);
            numerator = num_next >> D;

            // d_{i+1} = d_i * f_i
            denom_next = (denominator * f_factor);
            denominator = denom_next >> D;
        end

        // Result: numerator ≈ quotient (when denominator converges to 1)
        if (denom_is_zero) begin
            u_quotient = {D{1'b1}};  // Max value on divide-by-zero
            u_remainder = abs_dividend;
        end else begin
            u_quotient = numerator[D-1:0];
            // Remainder = dividend - quotient * divisor
            temp_rem = abs_dividend - (u_quotient * abs_divisor);
            u_remainder = temp_rem[D-1:0];
        end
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
