//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_eq (by n-bits)
// Module Name: structural_logical_eq
// Project Name: basic_combinational_logic
// Description: n-bit equality check using structural modeling (gate-level)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_eq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    wire [n-1:0] eq_bits;
    genvar i;
    generate
        for (i = 0; i < n; i = i + 1) begin : eq_bit
            xnor u_xnor (eq_bits[i], a[i], b[i]);
        end
    endgenerate
    and u_and (c, eq_bits[0], eq_bits[1], eq_bits[2], eq_bits[3], eq_bits[4], eq_bits[5], eq_bits[6], eq_bits[7]);
endmodule : structural_logical_eq
`default_nettype wire
