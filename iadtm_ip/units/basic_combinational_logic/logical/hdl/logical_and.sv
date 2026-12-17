//----------------------------------------------------------------------------- 
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: Reconstructed by GitHub Copilot
// Design Name: logical_and
// Module Name: logical_and
// Project Name: basic_combinational_logic
// Description: Selectable-model logical AND. c = (a != 0) && (b != 0)
//              (single-bit result). See behavioral_logical_and.sv for the
//              logical-vs-bitwise rationale.
//-----------------------------------------------------------------------------
`default_nettype none
module logical_and #(
    parameter integer n     = 32,
    parameter string  model = "structural"
) (
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    generate
        if (model == "structural") begin
            structural_logical_and #(.n(n)) u_structural_logical_and (.a(a), .b(b), .c(c));
        end
        else if (model == "behavioral") begin
            behavioral_logical_and #(.n(n)) u_behavioral_logical_and (.a(a), .b(b), .c(c));
        end
        else begin
            data_flow_logical_and #(.n(n)) u_data_flow_logical_and (.a(a), .b(b), .c(c));
        end
    endgenerate
endmodule : logical_and
`default_nettype wire
