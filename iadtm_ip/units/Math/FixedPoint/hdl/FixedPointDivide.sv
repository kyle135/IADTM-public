


`default_nettype none
module FixedPointDivide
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
    Divide
    #(  //-----------------------------------//------------------------------------------
        // Parameter(s)                      // Description(s)
        //-----------------------------------//------------------------------------------
        .D              ( D               ), // Data Path width in bits.
        .R              ( R               ), // Result width for division
        .TOP            ( "RTL"           )) // Modeling Technique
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


endmodule : FixedPointDivide
`default_nettype wire
