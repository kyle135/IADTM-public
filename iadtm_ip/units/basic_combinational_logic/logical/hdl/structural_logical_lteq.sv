//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_lteq (by n-bits)
// Module Name: structural_logical_lteq
// Project Name: basic_combinational_logic
// Description: n-bit less-than-or-equal check using gate-level structural modeling
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_lteq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire [n:0] lteq_chain;
    assign lteq_chain[n] = 1'b1;
    genvar i;
    generate
        for (i = n-1; i >= 0; i = i - 1) begin : lteq_compare
            wire lt_bit, eq_bit;
            // a[i] < b[i]
            and u_lt (lt_bit, ~a[i], b[i]);
            // a[i] == b[i]
            xnor u_eq (eq_bit, a[i], b[i]);
            // lteq_chain[i] = lt_bit | (eq_bit & lteq_chain[i+1])
            wire eq_and_lteq_next;
            and u_and (eq_and_lteq_next, eq_bit, lteq_chain[i+1]);
            or  u_or  (lteq_chain[i], lt_bit, eq_and_lteq_next);
        end
    endgenerate
    assign c = lteq_chain[0];
endmodule : structural_logical_lteq
`default_nettype wire
