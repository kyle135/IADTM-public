//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
    input  wire        i_rstn,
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
    logic [7:0] r_mpr [0:7];
    integer write_index;

    always_comb begin
        casez (i_mpr_mask)
            8'b1???????: o_mpr_rdata = r_mpr[7];
            8'b01??????: o_mpr_rdata = r_mpr[6];
            8'b001?????: o_mpr_rdata = r_mpr[5];
            8'b0001????: o_mpr_rdata = r_mpr[4];
            8'b00001???: o_mpr_rdata = r_mpr[3];
            8'b000001??: o_mpr_rdata = r_mpr[2];
            8'b0000001?: o_mpr_rdata = r_mpr[1];
            8'b00000001: o_mpr_rdata = r_mpr[0];
            default:     o_mpr_rdata = 8'h00;
        endcase
    end

    assign o_physical_addr = {r_mpr[i_logical_addr[15:13]], i_logical_addr[12:0]};
    assign o_cer_n = !((o_physical_addr[20:13] >= 8'hF8) &&
                       (o_physical_addr[20:13] <= 8'hFB));
    assign o_ce7_n = !((o_physical_addr[20:13] == 8'hFF) &&
                       (o_physical_addr[12:0] <= 13'h03FF));
    assign o_cek_n = !((o_physical_addr[20:13] == 8'hFF) &&
                       (o_physical_addr[12:0] >= 13'h0400) &&
                       (o_physical_addr[12:0] <= 13'h07FF));

    always_ff @(posedge i_clk) begin
        if (!i_rstn) begin
            for (write_index = 0; write_index < 8; write_index = write_index + 1)
                r_mpr[write_index] <= 8'h00;
        end
        else if (i_mpr_write) begin
            for (write_index = 0; write_index < 8; write_index = write_index + 1) begin
                if (i_mpr_mask[write_index])
                    r_mpr[write_index] <= i_mpr_wdata;
            end
        end
    end
endmodule : huc_6280_mmu
`default_nettype wire
