//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     FixedPointArithmetic
// Unit Name:   FixedPointMultiply
// Modeling:    Structural
// Description: Integration wrapper for the Multiply IP. Performs D-bit
//              signed or unsigned integer multiplication, producing an
//              R-bit full-width product.
//
// Parameters:
//   D   — Operand width in bits (default 32).
//   R   — Result width in bits (default 2*D).
//   TOP — Modeling technique selector (default "RTL").
//
// Ports:
//   a [D-1:0]        — Multiplicand
//   b [D-1:0]        — Multiplier
//   signed_unsigned   — 0 = unsigned, 1 = signed multiplication
//   c [R-1:0]        — Full-width product
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype none
module FixedPointMultiply
#(  //------------------------------------------//---------------------------------------
    // Parameter(s)                             // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int    D   = 32,                  // Data path width in bits
    parameter int    R   = 2 * D,               // Result width in bits
    parameter string TOP = "RTL"                // Modeling technique selector
)  (//------------------------------------------//---------------------------------------
    // Input(s)                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0] a,                      // Operand A
    input  wire [D-1:0] b,                      // Operand B
    input  wire         signed_unsigned,        // Signed/Unsigned Control Signals
    //------------------------------------------//---------------------------------------
    // Output(s)                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [R-1:0] c                       // Product
);

    //-----------------------------------------------------------------------------------
    // Local Net Declarations.
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------
    
    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    Multiply
    #(  //-------------------------------------//----------------------------------------
        // Parameter(s)                        // Description(s)
        //-------------------------------------//----------------------------------------
        .D              ( D                 ), // Data path width in bits
        .R              ( R                 ), // Result width in bits
        .TOP            ( TOP               )) // Modeling Technique
    u_Multiply                                 //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Inputs                              // Direction, size & description
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Operand A
        .b              ( b                 ), // [I][N] Operand B
        .signed_unsigned( signed_unsigned   ), // [I] Signed/Unsigned flag
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, size & description
        //-------------------------------------//----------------------------------------
        .c              ( c                 ));// [O][R] Result output

endmodule : FixedPointMultiply
`default_nettype wire
