//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// project_name: basic_combinational_logic
// unit_name:    bit_wise
// design_name:  behavioral_bit_wise_not
// module_name:  behavioral_bit_wise_not
// Dependencies: 
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_bit_wise_not
#(  //--------------------------------------//---------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//---------------------------------
    parameter integer n = 8                 // The width in bits of the operand and result.
)  (//--------------------------------------//---------------------------------
    // Input(s)                             // Description(s)
    //--------------------------------------//---------------------------------
    input  wire [n-1:0] a,                  // Operand A
    //--------------------------------------//---------------------------------
    // Output(s)                            // Description(s)
    //--------------------------------------//---------------------------------
    output reg  [n-1:0] c                   // Result C
);

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    always @* c = ~a;

endmodule : behavioral_bit_wise_not
`default_nettype wire
