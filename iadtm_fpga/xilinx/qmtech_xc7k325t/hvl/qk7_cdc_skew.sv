//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_cdc_skew.sv
//  Module:      qk7_cdc_skew
//  Description:
//      Bench only: a bus between two clocks whose bits arrive apart. Each change of a bit
//      gets there after a random time of its own, 0 to MAX_PS, so the far side catches some
//      bits new and some old. A Gray pointer survives that; a binary one does not. MAX_PS
//      is just under the 10 ns that ddr3_port.xdc allows the real paths.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module qk7_cdc_skew
#(  parameter int           W = 4,
    parameter int           MAX_PS = 9900
)  (input  wire  [W-1:0]    i_d,
    output logic [W-1:0]    o_q
);
    initial o_q = '0;
    for (genvar b = 0; b < W; b++) begin : GEN_BIT
        always begin
            @(i_d[b]);
            #(real'($urandom_range(MAX_PS)) / 1000.0);
            o_q[b] = i_d[b];
        end
    end : GEN_BIT
endmodule : qk7_cdc_skew
`default_nettype wire
