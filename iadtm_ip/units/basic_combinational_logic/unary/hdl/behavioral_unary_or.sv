//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name: behavioral_unary_or
// Module Name: behavioral_unary_or
// Project Name: basic_combinational_logic
// Description: n-bit unary OR reduction — output is 1 iff any input bit is 1
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_unary_or
#(  //----------------------------------//-------------------------------------
    parameter integer n = 8             // Width of the input vector
)  (
    input  wire [n-1:0] a,              // Input vector
    output reg          c               // Reduction result (|a)
);
    always_comb c = |a;
endmodule : behavioral_unary_or
`default_nettype wire