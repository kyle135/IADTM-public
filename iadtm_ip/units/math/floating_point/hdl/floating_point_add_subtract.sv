

`default_nettype none
module floating_point_add_subtract
#(  //------------------------------//---------------------------------------------------
    // Parameters                   // Descriptions
    //------------------------------//---------------------------------------------------
    parameter int M = 12,           // Mantissa bus width in bits
    parameter int E = 7,            // Exponenent bus width in bits
    parameter int S = 1,            // Sign bus width in bits
    parameter int N = M + E + S     // Floating Point bus width in bits
)  (//------------------------------//---------------------------------------------------
    // Inputs                       // Descriptions
    //------------------------------//---------------------------------------------------
    input wire [N-1:0]  a,          // Operand A
    input wire [N-1:0]  b,          // Operand B
    input wire          add_sub,    // Control signal to enable add or subtract
    //------------------------------//---------------------------------------------------
    // Outputs                      // Descriptions
    //------------------------------//---------------------------------------------------
    output wire [N-1:0]  sum        // Sum output
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam M_LSB = 0;               // Mantissa LSB location
    localparam M_MSB = M - 1;           // Mantissa MSB location
    localparam E_LSB = M_MSB + 1;       // Exponent LSB location
    localparam E_MSB = E_LSB + E - 1;   // Exponent MSB location
    localparam S_LSB = E_MSB + 1;       // Sign LSB location
    localparam S_MSB = S_LSB + S - 1;   // Sign MSB location

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    fixed_point_add_subtract
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .N          ( M                 ), // Datapath width in bits.
        .MODEL      ( "Structural"      ), // Modeling Technique
        .TOP        ( "ripple_carry_add"  )) // TOP to be used.
    u_fixed_point_addSubtract                //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Inputs                          // Direction, size & descriptions
        //---------------------------------//--------------------------------------------
        .add_sub    ( add_sub           ), // [I][1] Control signal to enable subtract
        .a          ( a[E_MSB:E_LSB]    ), // [I][M] Operand A
        .b          ( b[E_MSB:E_LSB]    ), // [I][M] Operand B
        //---------------------------------//--------------------------------------------
        // Outputs                         // Direction, size & descriptions
        //---------------------------------//--------------------------------------------
        .c          ( c[E_MSB:E_LSB]    ), // [O][M] Result C
        .co         ( co                ));// [O][1] Carry Out

endmodule : floating_point_add_subtract
`default_nettype wire
