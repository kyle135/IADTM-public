//----------------------------------------------------------------------------- 
// Company: It's All Digital To Me
// Engineer: (Reconstructed by GitHub Copilot)
// Design Name: data_flow_logical_and (by n-bits)
// Module Name: data_flow_logical_and
// Project Name: basic_combinational_logic
// Description: n-bit AND operation using dataflow modeling
//----------------------------------------------------------------------------- 
`default_nettype none
module data_flow_logical_and
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer n = 8             // The number of bits of the operands.
)  (//----------------------------------//-------------------------------------
    // Input(s)                         // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [n-1:0] a,              // Operand A
    input  wire [n-1:0] b,              // Operand B
    //----------------------------------//-------------------------------------
    // Output(s)                        // Description(s)
    //----------------------------------//-------------------------------------
    output wire [n-1:0] c               // Result C
);
    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    assign c = a & b;
endmodule : data_flow_logical_and
`default_nettype wire