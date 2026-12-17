//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: behavioral_logical_not (by n-bits)
// Module Name: behavioral_logical_not
// Project Name: basic_combinational_logic
// Description: n-bit NOT operation using behavioral modeling
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_logical_not
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    output reg  [n-1:0] c
);
    always_comb c = ~a;
endmodule : behavioral_logical_not
`default_nettype wire
