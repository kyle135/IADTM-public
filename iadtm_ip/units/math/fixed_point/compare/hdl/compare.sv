//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   compare
// Modeling:    Dataflow
// Description: Parameterised D-bit comparator. Compares two D-bit input
//              vectors and outputs three mutually-exclusive flags:
//                gt — 1 when a > b
//                eq — 1 when a == b
//                lt — 1 when a < b
//
//              The `signed_unsigned` input selects interpretation:
//                0 → unsigned comparison
//                1 → signed (two's-complement) comparison
//
// Parameters:
//   D — Input width in bits (default 32).
//
// Ports:
//   a [D-1:0]        — First  input operand
//   b [D-1:0]        — Second input operand
//   signed_unsigned   — 0 = unsigned, 1 = signed comparison
//   gt                — Greater-than flag
//   eq                — Equal flag
//   lt                — Less-than flag
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------

`default_nettype wire
module compare
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D = 32                // Input width in bits
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] a,              // Input vector
    input  wire [D-1:0] b,              // Input vector
    input  wire         signed_unsigned,// Signed comparison
    //----------------------------------//-------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-------------------------------------
    output wire         gt,             // Greater than
    output wire         eq,             // Equal
    output wire         lt              // Less than 
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Type defintions
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous assignment and combinational logic
    //-------------------------------------------------------------------------
    assign gt = signed_unsigned ? $signed(a) > $signed(b) : a > b;
    assign eq = signed_unsigned ? $signed(a) == $signed(b) : a == b;
    assign lt = signed_unsigned ? $signed(a) < $signed(b) : a < b;

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : compare
`default_nettype wire