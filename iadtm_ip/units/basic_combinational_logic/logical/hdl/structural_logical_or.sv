//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_or (by n-bits)
// Module Name: structural_logical_or
// Project Name: basic_combinational_logic
// Description: n-bit OR operation using structural modeling (gate-level)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_or
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire [n-1:0] c
);
    genvar i;
    generate
        for (i = 0; i < n; i = i + 1) begin : or_bit
            or u_or (c[i], a[i], b[i]);
        end
    endgenerate
endmodule : structural_logical_or
`default_nettype wire
