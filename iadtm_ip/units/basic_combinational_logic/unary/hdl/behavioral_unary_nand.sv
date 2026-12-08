//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name: behavioral_unary_nand
// Module Name: behavioral_unary_nand
// Project Name: basic_combinational_logic
// Description: n-bit unary NAND reduction — output is 0 iff all input bits are 1
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_unary_nand
#(  //----------------------------------//-------------------------------------
    parameter integer n = 8             // Width of the input vector
)  (
    input  wire [n-1:0] a,              // Input vector
    output reg          c               // Reduction result (~&a)
);
    always_comb c = ~&a;
endmodule : behavioral_unary_nand
`default_nettype wire