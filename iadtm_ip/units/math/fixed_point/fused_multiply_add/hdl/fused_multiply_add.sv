// Author: Kyle D. Gilsdorf
`default_nettype none

module fused_multiply_add
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Multiplicand width in bits
)
(   //------------------------------------------//---------------------------------------
    // Operands                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0]   i_multiplicand,       // Multiplicand in the selected mode
    input  wire [D-1:0]   i_multiplier,         // Multiplier in the selected mode
    input  wire [2*D-1:0] i_addend,             // Addend at the product binary-point scale
    input  wire           i_signed_unsigned,    // 0 = unsigned, 1 = signed two's complement
    //------------------------------------------//---------------------------------------
    // Results                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [2*D-1:0] o_result,             // Low 2*D bits of multiplicand*multiplier+addend
    output wire           o_overflow            // Unsigned carry or signed overflow
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire [2*D-1:0] w_product;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    multiply
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                 ), // Multiplicand width
        .R                  ( 2*D               ), // Full product width
        .TOP                ( "behavioral"      )) // Existing multiplier architecture
    u_multiply                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Operands                                // Descriptions
        //-----------------------------------------//------------------------------------
        .a                  ( i_multiplicand    ), // Multiplicand
        .b                  ( i_multiplier      ), // Multiplier
        .signed_unsigned    ( i_signed_unsigned ), // Arithmetic mode
        //-----------------------------------------//------------------------------------
        // Result                                  // Descriptions
        //-----------------------------------------//------------------------------------
        .c                  ( w_product         ));// Full-width product

    add
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 2*D               ), // Product and addend width
        .TOP                ( "ripple_carry_add")) // Mode-correct overflow architecture
    u_add                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Operands                                // Descriptions
        //-----------------------------------------//------------------------------------
        .a                  ( w_product         ), // Full-width product
        .b                  ( i_addend          ), // Product-scale addend
        .ci                 ( 1'b0              ), // No carry input
        .signed_unsigned    ( i_signed_unsigned ), // Arithmetic mode
        //-----------------------------------------//------------------------------------
        // Results                                 // Descriptions
        //-----------------------------------------//------------------------------------
        .c                  ( o_result          ), // Fused result
        .co                 ( o_overflow        ));// Carry or signed overflow

endmodule : fused_multiply_add

`default_nettype wire
