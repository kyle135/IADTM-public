//----------------------------------------------------------------------------- 
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Reconstructed by GitHub Copilot
// Design Name: logical_gteq
// Module Name: logical_gteq
// Project Name: basic_combinational_logic
// Description: Selectable-model logical gteq comparison
//-----------------------------------------------------------------------------
`default_nettype none
module logical_gteq #(
    parameter integer n     = 32,
    parameter string  model = "structural"
) (
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    generate
        if (model == "structural") begin
            structural_logical_gteq #(.n(n)) u_structural_logical_gteq (.a(a), .b(b), .c(c));
        end
        else if (model == "behavioral") begin
            behavioral_logical_gteq #(.n(n)) u_behavioral_logical_gteq (.a(a), .b(b), .c(c));
        end
        else begin
            data_flow_logical_gteq #(.n(n)) u_data_flow_logical_gteq (.a(a), .b(b), .c(c));
        end
    endgenerate
endmodule : logical_gteq
`default_nettype wire
