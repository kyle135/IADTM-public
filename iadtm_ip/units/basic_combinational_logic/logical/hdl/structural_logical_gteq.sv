//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_gteq (by n-bits)
// Module Name: structural_logical_gteq
// Project Name: basic_combinational_logic
// Description: n-bit greater-than-or-equal check using gate-level structural modeling
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_gteq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire [n:0] gt_chain;
    wire [n-1:0] eq_chain;
    assign gt_chain[n] = 1'b1;
    genvar i;
    generate
        for (i = n-1; i >= 0; i = i - 1) begin : gteq_compare
            wire gt_bit, eq_bit;
            // a[i] > b[i]
            and u_gt (gt_bit, a[i], ~b[i]);
            // a[i] == b[i]
            xnor u_eq (eq_bit, a[i], b[i]);
            // gt_chain[i] = gt_bit | (eq_bit & gt_chain[i+1])
            wire eq_and_gt_next;
            and u_and (eq_and_gt_next, eq_bit, gt_chain[i+1]);
            or  u_or  (gt_chain[i], gt_bit, eq_and_gt_next);
        end
    endgenerate
    assign c = gt_chain[0];
endmodule : structural_logical_gteq
`default_nettype wire
