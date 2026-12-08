//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name: behavioral_unary_nxor
// Module Name: behavioral_unary_nxor
// Project Name: basic_combinational_logic
// Description: n-bit unary NXOR (XNOR) reduction — alias for behavioral_unary_xnor
//              output is 1 iff even number of 1s in input vector
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_unary_nxor
#(  //----------------------------------//-------------------------------------
    parameter integer n = 8             // Width of the input vector
)  (
    input  wire [n-1:0] a,              // Input vector
    output reg          c               // Reduction result (~^a)
);
    always_comb c = ~^a;
endmodule : behavioral_unary_nxor
`default_nettype wire