//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc_6280_mmu.sv
//  Module:      huc_6280_mmu
//  Description:
//      Implements the eight HuC6280 Memory Page Registers, logical-to-physical
//      translation, and external work-RAM, VDC, and VCE chip-select decode.
//
//  Date:        2026-08-02
//---------------------------------------------------------------------------------------
`default_nettype none
module huc_6280_mmu (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire [15:0] i_logical_addr,
    input  wire        i_mpr_write,
    input  wire [7:0]  i_mpr_mask,
    input  wire [7:0]  i_mpr_wdata,
    output logic [7:0] o_mpr_rdata,
    output logic [20:0] o_physical_addr,
    output logic       o_cer_n,
    output logic       o_ce7_n,
    output logic       o_cek_n
);
    logic [7:0] r_mpr0;
    logic [7:0] r_mpr1;
    logic [7:0] r_mpr2;
    logic [7:0] r_mpr3;
    logic [7:0] r_mpr4;
    logic [7:0] r_mpr5;
    logic [7:0] r_mpr6;
    logic [7:0] r_mpr7;

    always_comb begin
        casez (i_mpr_mask)
            8'b1???????: o_mpr_rdata = r_mpr7;
            8'b01??????: o_mpr_rdata = r_mpr6;
            8'b001?????: o_mpr_rdata = r_mpr5;
            8'b0001????: o_mpr_rdata = r_mpr4;
            8'b00001???: o_mpr_rdata = r_mpr3;
            8'b000001??: o_mpr_rdata = r_mpr2;
            8'b0000001?: o_mpr_rdata = r_mpr1;
            8'b00000001: o_mpr_rdata = r_mpr0;
            default:     o_mpr_rdata = 8'h00;
        endcase
    end

    always_comb begin
        case (i_logical_addr[15:13])
            3'd0: o_physical_addr = {r_mpr0, i_logical_addr[12:0]};
            3'd1: o_physical_addr = {r_mpr1, i_logical_addr[12:0]};
            3'd2: o_physical_addr = {r_mpr2, i_logical_addr[12:0]};
            3'd3: o_physical_addr = {r_mpr3, i_logical_addr[12:0]};
            3'd4: o_physical_addr = {r_mpr4, i_logical_addr[12:0]};
            3'd5: o_physical_addr = {r_mpr5, i_logical_addr[12:0]};
            3'd6: o_physical_addr = {r_mpr6, i_logical_addr[12:0]};
            default: o_physical_addr = {r_mpr7, i_logical_addr[12:0]};
        endcase
    end
    assign o_cer_n = !((o_physical_addr[20:13] >= 8'hF8) &&
                       (o_physical_addr[20:13] <= 8'hFB));
    assign o_ce7_n = !((o_physical_addr[20:13] == 8'hFF) &&
                       (o_physical_addr[12:0] <= 13'h03FF));
    assign o_cek_n = !((o_physical_addr[20:13] == 8'hFF) &&
                       (o_physical_addr[12:0] >= 13'h0400) &&
                       (o_physical_addr[12:0] <= 13'h07FF));

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_mpr0 <= 8'h00;
            r_mpr1 <= 8'h00;
            r_mpr2 <= 8'h00;
            r_mpr3 <= 8'h00;
            r_mpr4 <= 8'h00;
            r_mpr5 <= 8'h00;
            r_mpr6 <= 8'h00;
            r_mpr7 <= 8'h00;
        end
        else if (i_mpr_write) begin
            if (i_mpr_mask[0]) r_mpr0 <= i_mpr_wdata;
            if (i_mpr_mask[1]) r_mpr1 <= i_mpr_wdata;
            if (i_mpr_mask[2]) r_mpr2 <= i_mpr_wdata;
            if (i_mpr_mask[3]) r_mpr3 <= i_mpr_wdata;
            if (i_mpr_mask[4]) r_mpr4 <= i_mpr_wdata;
            if (i_mpr_mask[5]) r_mpr5 <= i_mpr_wdata;
            if (i_mpr_mask[6]) r_mpr6 <= i_mpr_wdata;
            if (i_mpr_mask[7]) r_mpr7 <= i_mpr_wdata;
        end
    end
endmodule : huc_6280_mmu
`default_nettype wire
