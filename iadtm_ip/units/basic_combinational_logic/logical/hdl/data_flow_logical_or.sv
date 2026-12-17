//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: data_flow_logical_or (by n-bits)
// Module Name: data_flow_logical_or
// Project Name: basic_combinational_logic
// Description: n-bit OR operation using dataflow modeling
//-----------------------------------------------------------------------------
`default_nettype none
module data_flow_logical_or
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire [n-1:0] c
);
    assign c = a | b;
endmodule : data_flow_logical_or
`default_nettype wire
