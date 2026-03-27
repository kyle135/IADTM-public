//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Engineer: (Reconstructed by Copilot)
// Design Name: behavioral_logical_and (by n-bits)
// Module Name: behavioral_logical_and
// Project Name: basic_combinational_logic
// Description: n-bit AND operation using behavioral modeling
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_logical_and
#(  //----------------------------------//-------------------------------------
    parameter integer n = 8             // The number of bits of the operands.
)  (
    input  wire [n-1:0] a,              // Operand A
    input  wire [n-1:0] b,              // Operand B
    output reg  [n-1:0] c               // Result C
);
    always_comb c = a & b;
endmodule : behavioral_logical_and
`default_nettype wire