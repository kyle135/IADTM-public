//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: behavioral_logical_lt (by n-bits)
// Module Name: behavioral_logical_lt
// Project Name: basic_combinational_logic
// Description: n-bit less-than check using behavioral modeling
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_logical_lt
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output reg          c
);
    always_comb c = (a < b);
endmodule : behavioral_logical_lt
`default_nettype wire
