//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Engineer: (Reconstructed by Copilot)
// Design Name: structural_logical_and (by n-bits)
// Module Name: structural_logical_and
// Project Name: basic_combinational_logic
// Description: n-bit AND operation using structural modeling (gate-level)
//-----------------------------------------------------------------------------
`default_nettype none
module structural_logical_and
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire [n-1:0] c
);
    genvar i;
    generate
        for (i = 0; i < n; i = i + 1) begin : and_bit
            and u_and (c[i], a[i], b[i]);
        end
    endgenerate
endmodule : structural_logical_and
`default_nettype wire