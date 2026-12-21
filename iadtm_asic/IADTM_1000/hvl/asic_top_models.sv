//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        asic_top_models.sv
// Modules:     ddr2_controller, pcie_endpoint
// Description: Models of asic_top's two black boxes for its benches. The DDR2 model answers the
//              controller's app interface only: no DDR2 pins, no timing. With stall_pct set it
//              refuses commands at random and delays read data by up to 7 clocks.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module ddr2_controller (
    input  wire         i_sys_clk, i_sys_rst_n,
    output wire [12:0]  o_ddr2_addr,
    output wire [ 2:0]  o_ddr2_ba,
    output wire         o_ddr2_ras_n, o_ddr2_cas_n, o_ddr2_we_n,
    output wire [ 1:0]  o_ddr2_ck_p, o_ddr2_ck_n, o_ddr2_cke, o_ddr2_cs_n,
    output wire [ 3:0]  o_ddr2_dm,
    inout  wire [31:0]  t_ddr2_dq,
    inout  wire [ 3:0]  t_ddr2_dqs_p, t_ddr2_dqs_n,
    output wire [ 1:0]  o_ddr2_odt,
    output wire         o_init_calib_complete,
    input  wire [ 2:0]  i_app_cmd,
    input  wire [26:0]  i_app_addr,
    input  wire         i_app_en,
    output wire         o_app_rdy,
    input  wire [255:0] i_app_wdf_data,
    input  wire [ 31:0] i_app_wdf_mask,
    input  wire         i_app_wdf_wren, i_app_wdf_end,
    output wire         o_app_wdf_rdy,
    output logic [255:0] o_app_rd_data,
    output logic        o_app_rd_data_valid, o_app_rd_data_end
);
    bit           calib_done = 1'b0;            // Set by the bench
    logic [255:0] mem [logic [26:0]];
    int           n_writes = 0, n_reads = 0, n_early = 0;
    logic [26:0]  wr_addr [$];

    assign {o_ddr2_addr, o_ddr2_ba, o_ddr2_ck_p, o_ddr2_ck_n, o_ddr2_cke, o_ddr2_dm, o_ddr2_odt} = '0;
    assign {o_ddr2_ras_n, o_ddr2_cas_n, o_ddr2_we_n, o_ddr2_cs_n} = '1;
    assign o_init_calib_complete = calib_done;
    int           stall_pct = 0;                // Set by the bench
    logic         stall = 1'b0;
    logic [255:0] rd_data;
    int           rd_wait = -1;                 // Clocks until the read data, -1 for no read
    assign o_app_rdy     = calib_done && !stall;
    assign o_app_wdf_rdy = calib_done && !stall;

    // A 32-bit word by its byte address
    function automatic logic [31:0] word(input logic [31:0] address);
        logic [26:0] line = {3'b0, address[28:5]};
        return mem.exists(line) ? mem[line][32 * address[4:2] +: 32] : 32'hBAD0_BAD0;
    endfunction

    always @(posedge i_sys_clk) begin
        o_app_rd_data_valid <= 1'b0;
        o_app_rd_data_end   <= 1'b0;
        stall <= int'($urandom_range(99)) < stall_pct;
        if (!i_sys_rst_n) rd_wait = -1;
        else begin
            if (rd_wait == 0) begin
                o_app_rd_data       <= rd_data;
                o_app_rd_data_valid <= 1'b1;
                o_app_rd_data_end   <= 1'b1;
            end
            if (rd_wait >= 0) rd_wait--;
            if (i_app_en && !calib_done) n_early++;
            if (i_app_en && o_app_rdy) begin
                if (i_app_cmd == 3'b000) wr_addr.push_back(i_app_addr);
                else begin
                    n_reads++;
                    rd_data = mem.exists(i_app_addr) ? mem[i_app_addr] : {8{32'hBAD0_BAD0}};
                    rd_wait = (stall_pct == 0) ? 0 : int'($urandom_range(7));
                end
            end
            if (i_app_wdf_wren && o_app_wdf_rdy && wr_addr.size() != 0) begin
                automatic logic [26:0]  a = wr_addr.pop_front();
                automatic logic [255:0] v = mem.exists(a) ? mem[a] : {8{32'hBAD0_BAD0}};
                for (int b = 0; b < 32; b++) if (!i_app_wdf_mask[b]) v[8*b +: 8] = i_app_wdf_data[8*b +: 8];
                mem[a] = v;
                n_writes++;
            end
        end
    end
endmodule : ddr2_controller

// No link and no traffic
module pcie_endpoint (
    input  wire         i_sys_clk, i_pcie_refclk, i_pcie_perst_n,
    input  wire [ 3:0]  i_pcie_rxp, i_pcie_rxn,
    output wire [ 3:0]  o_pcie_txp, o_pcie_txn,
    output wire         o_user_clk, o_user_reset, o_user_lnk_up,
    output wire [63:0]  o_m_axis_rx_tdata,
    output wire [ 7:0]  o_m_axis_rx_tkeep,
    output wire         o_m_axis_rx_tvalid,
    input  wire         i_m_axis_rx_tready,
    output wire         o_m_axis_rx_tlast,
    input  wire [63:0]  i_s_axis_tx_tdata,
    input  wire [ 7:0]  i_s_axis_tx_tkeep,
    input  wire         i_s_axis_tx_tvalid,
    output wire         o_s_axis_tx_tready,
    input  wire         i_s_axis_tx_tlast
);
    assign {o_pcie_txp, o_pcie_txn, o_user_clk, o_user_lnk_up} = '0;
    assign {o_m_axis_rx_tdata, o_m_axis_rx_tkeep, o_m_axis_rx_tvalid, o_m_axis_rx_tlast} = '0;
    assign o_user_reset       = 1'b1;
    assign o_s_axis_tx_tready = 1'b1;
endmodule : pcie_endpoint

`default_nettype wire
