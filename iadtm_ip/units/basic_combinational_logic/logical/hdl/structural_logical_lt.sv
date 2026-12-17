//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_lt (by n-bits)
// Module Name: structural_logical_lt
// Project Name: basic_combinational_logic
// Description: n-bit less-than check using gate-level structural modeling
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_lt
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire [n:0] lt_chain;
    assign lt_chain[n] = 1'b0;
    genvar i;
    generate
        for (i = n-1; i >= 0; i = i - 1) begin : lt_compare
            wire lt_bit, eq_bit;
            // a[i] < b[i]
            and u_lt (lt_bit, ~a[i], b[i]);
            // a[i] == b[i]
            xnor u_eq (eq_bit, a[i], b[i]);
            // lt_chain[i] = lt_bit | (eq_bit & lt_chain[i+1])
            wire eq_and_lt_next;
            and u_and (eq_and_lt_next, eq_bit, lt_chain[i+1]);
            or  u_or  (lt_chain[i], lt_bit, eq_and_lt_next);
        end
    endgenerate
    assign c = lt_chain[0];
endmodule : structural_logical_lt
`default_nettype wire
