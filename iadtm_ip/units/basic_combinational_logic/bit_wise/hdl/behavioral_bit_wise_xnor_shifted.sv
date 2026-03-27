//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  behavioral_bit_wise_xnor_shifted
// module_name:  behavioral_bit_wise_xnor_shifted
// Dependencies: 
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_bit_wise_xnor_shifted
#(  //--------------------------------------//---------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//---------------------------------
    parameter integer n = 8                 // The width in bits of the operands and result.
    , parameter integer s = 1               // The number of bits to shift.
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
    always @* c = ~((a ^ b) << s);

endmodule : behavioral_bit_wise_xnor_shifted
`default_nettype wire
