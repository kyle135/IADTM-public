//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_divide
// Modeling:    Structural
// Description: Integration wrapper for the divide IP. Performs D-bit
//              signed or unsigned integer division, producing an R-bit
//              quotient.
//
// Parameters:
//   D   — Operand width in bits (default 32).
//   R   — Result width in bits (default 2*D).
//   TOP — Modeling technique selector (default "RTL").
//
// Ports:
//   a [D-1:0]        — Dividend
//   b [D-1:0]        — Divisor
//   signed_unsigned   — 0 = unsigned, 1 = signed division
//   c [R-1:0]        — Quotient
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype none
module fixed_point_divide
#(  //---------------------------------------//------------------------------------------
    // Parameter(s)                          // Descriptions
    //---------------------------------------//------------------------------------------
    parameter integer D   = 32,              // Data Path width in bits.
    parameter integer R   = 2*D,              // Result width for division
    parameter string  TOP = "RTL"            // Modeling Technique
)  (//---------------------------------------//------------------------------------------
    // Inputs                                // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire [D-1:0] a,                   // Operand A
    input  wire [D-1:0] b,                   // Operand B
    input  wire         signed_unsigned,     // Signed/Unsigned flag
    //---------------------------------------//------------------------------------------
    // Outputs                               // Descriptions
    //---------------------------------------//------------------------------------------
    output wire [R-1:0] c                    // Result
);



    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    divide
    #(  //-----------------------------------//------------------------------------------
        // Parameter(s)                      // Description(s)
        //-----------------------------------//------------------------------------------
        .D              ( D               ), // Data Path width in bits.
        .R              ( R               ), // Result width for division
        .TOP            ( TOP             )) // Modeling Technique
    u_Divide                                 //------------------------------------------
    (   //-----------------------------------//------------------------------------------
        // Inputs                            // Direction, Size & Descriptions
        //-----------------------------------//------------------------------------------
        .a              ( a               ), // [I][N] Operand A
        .b              ( b               ), // [I][N] Operand B
        .signed_unsigned( signed_unsigned ), // [I][1] Signed/Unsigned flag
        //----------------------------------//-------------------------------------------
        // Outputs                           // Direction, Size & Descriptions
        //-----------------------------------//------------------------------------------
        .c              ( c               ));// [O][R] Result of division


endmodule : fixed_point_divide
`default_nettype wire
