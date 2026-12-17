//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_and (by n-bits)
// Module Name: structural_logical_and
// Project Name: basic_combinational_logic
// Description: n-bit logical AND: c = 1 iff (a != 0) && (b != 0). Single-bit
//              result — see behavioral_logical_and.sv for rationale.
//              Uses reduction-OR per operand to detect non-zero, then a
//              two-input AND primitive to combine. (A pure gate tree would
//              cascade (n-1) OR primitives per operand; the reduction is
//              equivalent and parameterisable without a generate loop.)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_and
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire a_any;
    wire b_any;
    assign a_any = |a;
    assign b_any = |b;
    and u_and (c, a_any, b_any);
endmodule : structural_logical_and
`default_nettype wire
