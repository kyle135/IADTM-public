//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: data_flow_logical_gteq (by n-bits)
// Module Name: data_flow_logical_gteq
// Project Name: basic_combinational_logic
// Description: n-bit greater-than-or-equal check using dataflow modeling
//-----------------------------------------------------------------------------
`default_nettype none
module data_flow_logical_gteq
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    input  wire [n-1:0] b,
    output wire         c
);
    assign c = (a >= b);
endmodule : data_flow_logical_gteq
`default_nettype wire
