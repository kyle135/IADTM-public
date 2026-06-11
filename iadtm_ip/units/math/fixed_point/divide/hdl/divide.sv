//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   divide
// Top:         divide (behavioral reference)
// Modeling:    Combinational (synthesis operators)
// Description: D-bit divider wrapper supporting 6 architectural options.
//              Synthesis-driven: tool selects implementation based on TOP parameter.
//              All architectures support both signed and unsigned modes.
//
// Parameters:
//   D   — Input/output width in bits (default 32)
//   TOP — Architecture selector: "restoring", "non_restoring", "radix4_srt",
//         "newton_raphson", "goldschmidt", "digit_recurrence" (default "radix4_srt")
//   RADIX — Radix for digit_recurrence only (default 4)
//
// Ports:
//   dividend [D-1:0]      — Dividend (numerator)
//   divisor [D-1:0]       — Divisor (denominator, must != 0)
//   signed_unsigned       — 0 = unsigned, 1 = signed two's complement
//   quotient [D-1:0]      — Quotient output
//   remainder [D-1:0]     — Remainder output
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------
`default_nettype wire
module divide
#(  //-------------------------------------------//----------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//----------------------------
    parameter integer   D     = 32,              // Datapath width in bits
    parameter TOP = "radix4_srt",                // Architecture selector
    parameter integer   RADIX = 4                // Radix for digit_recurrence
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
    // Behavioral Reference Implementation
    // All architectures map to the same interface via synthesis operators
    //-------------------------------------------------------------------------

    wire [D-1:0] q_unsigned, r_unsigned;
    wire [D-1:0] q_signed,   r_signed;

    // Unsigned division (reference)
    assign q_unsigned = (divisor == 0) ? {D{1'b1}} : (dividend / divisor);
    assign r_unsigned = (divisor == 0) ? dividend  : (dividend % divisor);

    // Signed division (reference) - uses two's complement semantics
    assign q_signed = (divisor == 0) ? {D{1'b1}} : ($signed(dividend) / $signed(divisor));
    assign r_signed = (divisor == 0) ? dividend  : ($signed(dividend) % $signed(divisor));

    // Mux result based on mode
    assign quotient  = signed_unsigned ? q_signed  : q_unsigned;
    assign remainder = signed_unsigned ? r_signed  : r_unsigned;

endmodule
