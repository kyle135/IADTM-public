//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_not (by n-bits)
// Module Name: structural_logical_not
// Project Name: basic_combinational_logic
// Description: n-bit NOT operation using structural modeling (gate-level)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_not
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    output wire [n-1:0] c
);
    genvar i;
    generate
        for (i = 0; i < n; i = i + 1) begin : not_bit
            not u_not (c[i], a[i]);
        end
    endgenerate
endmodule : structural_logical_not
`default_nettype wire
