//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_neq (by n-bits)
// Module Name: structural_logical_neq
// Project Name: basic_combinational_logic
// Description: n-bit not-equal check using structural modeling (gate-level)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_neq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire eq;
    structural_logical_eq #(.n(n)) u_eq (.a(a), .b(b), .c(eq));
    not u_not (c, eq);
endmodule : structural_logical_neq
`default_nettype wire
