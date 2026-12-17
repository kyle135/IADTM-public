//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: behavioral_logical_and (by n-bits)
// Module Name: behavioral_logical_and
// Project Name: basic_combinational_logic
// Description: n-bit logical AND: c = (a != 0) && (b != 0). Single-bit
//              result — matches the unit's "logical" semantics and the
//              scoreboard's `output_item.c == (a && b)` reference (see
//              logical_scoreboard.svh). Bitwise AND lives in basic_*/bit_wise.
//-----------------------------------------------------------------------------
`default_nettype none
module behavioral_logical_and
#(  //----------------------------------//-------------------------------------
    parameter integer n = 8             // The number of bits of the operands.
)  (
    input  wire [n-1:0] a,              // Operand A
    input  wire [n-1:0] b,              // Operand B
    output reg          c               // 1 iff a != 0 && b != 0
);
    always_comb c = (|a) && (|b);
endmodule : behavioral_logical_and
`default_nettype wire
