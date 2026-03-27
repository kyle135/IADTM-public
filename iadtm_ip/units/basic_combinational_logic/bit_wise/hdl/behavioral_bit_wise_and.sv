//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  behavioral_bit_wise_and
// module_name:  behavioral_bit_wise_and
// Dependencies: 
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_bit_wise_and
#(  //--------------------------------------//---------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//---------------------------------
    parameter integer n = 8                 // The width in bits of the operands and result.
)  (//--------------------------------------//---------------------------------
    // Input(s)                             // Description(s)
    //--------------------------------------//---------------------------------
    input  wire [n-1:0] a,                  // Operand A
    input  wire [n-1:0] b,                  // Operand B
    //--------------------------------------//---------------------------------
    // Output(s)                            // Description(s)
    //--------------------------------------//---------------------------------
    output reg  [n-1:0] c                   // Result C
);

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    //       Truth Table
    // .------.------.------.
    // | a[i] | b[i] | c[i] |
    // :------+------+------:
    // |  0   |  0   |  0   |
    // |  0   |  1   |  0   |
    // |  1   |  0   |  0   |
    // |  1   |  1   |  1   |
    // '------'------'------'
    always @* c = a & b;

endmodule : behavioral_bit_wise_and
`default_nettype wire
