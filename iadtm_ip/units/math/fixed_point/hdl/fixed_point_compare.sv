//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_compare
// Modeling:    Structural
// Description: Integration wrapper for the compare IP. Provides signed and
//              unsigned D-bit comparison producing greater-than, equal, and
//              less-than flags.
//
// Parameters:
//   D   — Input width in bits (default 32).
//   TOP — Comparator architecture selector (default "behavioral").
//
// Ports:
//   a [D-1:0]        — First operand
//   b [D-1:0]        — Second operand
//   signed_unsigned   — 0 = unsigned, 1 = signed comparison
//   gt               — Greater-than flag
//   eq               — Equal flag
//   lt               — Less-than flag
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype wire
module fixed_point_compare
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D   = 32,             // Input width in bits
    parameter TOP = "behavioral"        // Comparator architecture selector (fastest per Quartus sweep)
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Descriptions
    //--------------------- -------------//-------------------------------------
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

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    compare
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( D                 ), // Input width in bits
        .TOP            ( TOP               )) // Architecture selector
    u_Compare                                  //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Inputs                              // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Input vector
        .b              ( b                 ), // [I][N] Input vector
        .signed_unsigned( signed_unsigned   ), // [I][1] Signed comparison
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .gt             ( gt                ), // [O][1] Greater than
        .eq             ( eq                ), // [O][1] Equal
        .lt             ( lt                ));// [O][1] Less than

endmodule : fixed_point_compare
`default_nettype wire
