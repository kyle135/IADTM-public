//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc_6280_gpio.sv
//  Module:      huc_6280_gpio
//---------------------------------------------------------------------------------------
`default_nettype none
module huc_6280_gpio (
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_cs,
    input  wire       i_write,
    input  wire [7:0] i_wdata,
    input  wire [7:0] i_gpi,
    output logic [7:0] o_rdata,
    output logic [7:0] o_gpo
);
    always_comb begin
        o_rdata = 8'h00;
        if (i_cs && !i_write)
            o_rdata = i_gpi;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            o_gpo <= 8'hFF;
        else if (i_cs && i_write)
            o_gpo <= i_wdata;
    end
endmodule : huc_6280_gpio
`default_nettype wire
