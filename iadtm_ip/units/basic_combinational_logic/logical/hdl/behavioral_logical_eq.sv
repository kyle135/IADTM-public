//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: behavioral_logical_eq (by n-bits)
// Module Name: behavioral_logical_eq
// Project Name: basic_combinational_logic
// Description: n-bit equality check using behavioral modeling
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_logical_eq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output reg          c
);
    always_comb c = (a == b);
endmodule : behavioral_logical_eq
`default_nettype wire
