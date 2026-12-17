//-----------------------------------------------------------------------------
// Company: It's All Digital To Me
// Author:  Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer: (Reconstructed by Copilot)
// Design Name: data_flow_logical_not (by n-bits)
// Module Name: data_flow_logical_not
// Project Name: basic_combinational_logic
// Description: n-bit NOT operation using dataflow modeling
//-----------------------------------------------------------------------------
`default_nettype none
module data_flow_logical_not
#(  parameter integer n = 8 )
(
    input  wire [n-1:0] a,
    output wire [n-1:0] c
);
    assign c = ~a;
endmodule : data_flow_logical_not
`default_nettype wire
