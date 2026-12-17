//----------------------------------------------------------------------------- 
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Reconstructed by GitHub Copilot
// Design Name: logical_neq
// Module Name: logical_neq
// Project Name: basic_combinational_logic
// Description: Selectable-model logical neq comparison
//-----------------------------------------------------------------------------
`default_nettype none
module logical_neq #(
    parameter integer n     = 32,
    parameter string  model = "structural"
) (
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    generate
        if (model == "structural") begin
            structural_logical_neq #(.n(n)) u_structural_logical_neq (.a(a), .b(b), .c(c));
        end
        else if (model == "behavioral") begin
            behavioral_logical_neq #(.n(n)) u_behavioral_logical_neq (.a(a), .b(b), .c(c));
        end
        else begin
            data_flow_logical_neq #(.n(n)) u_data_flow_logical_neq (.a(a), .b(b), .c(c));
        end
    endgenerate
endmodule : logical_neq
`default_nettype wire
