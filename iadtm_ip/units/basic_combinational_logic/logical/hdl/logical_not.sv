//----------------------------------------------------------------------------- 
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Reconstructed by GitHub Copilot
// Design Name: logical_not
// Module Name: logical_not
// Project Name: basic_combinational_logic
// Description: Selectable-model logical not operation
//-----------------------------------------------------------------------------
`default_nettype none
module logical_not #(
    parameter integer n     = 32,
    parameter string  model = "structural"
) (
    input  wire [n-1:0] a,
    output wire [n-1:0] c
);
    generate
        if (model == "structural") begin
            structural_logical_not #(.n(n)) u_structural_logical_not (.a(a), .c(c));
        end
        else if (model == "behavioral") begin
            behavioral_logical_not #(.n(n)) u_behavioral_logical_not (.a(a), .c(c));
        end
        else begin
            data_flow_logical_not #(.n(n)) u_data_flow_logical_not (.a(a), .c(c));
        end
    endgenerate
endmodule : logical_not
`default_nettype wire
