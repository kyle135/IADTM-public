//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ddr3_mig_timed_model.sv
//  Module:      ddr3_mig
//  Description:
//      Simulation stand-in for the DDR3 controller that Vivado generates, with the DDR3's
//      timing (qk7_ui_model.sv, which says what it rests on) and 256 MB of memory: for the
//      latency image's bench. ddr3_mig_model.sv has the same ports, random timing and
//      planted faults.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ddr3_mig
(   inout  wire  [15:0]   ddr3_dq,
    inout  wire  [1:0]    ddr3_dqs_n,
    inout  wire  [1:0]    ddr3_dqs_p,
    output wire  [13:0]   ddr3_addr,
    output wire  [2:0]    ddr3_ba,
    output wire           ddr3_ras_n,
    output wire           ddr3_cas_n,
    output wire           ddr3_we_n,
    output wire           ddr3_reset_n,
    output wire  [0:0]    ddr3_ck_p,
    output wire  [0:0]    ddr3_ck_n,
    output wire  [0:0]    ddr3_cke,
    output wire  [1:0]    ddr3_dm,
    output wire  [0:0]    ddr3_odt,
    input  wire           sys_clk_i,
    input  wire           sys_rst,              // Active low
    output wire           ui_clk,
    output wire           ui_clk_sync_rst,
    output wire           init_calib_complete,
    output wire  [11:0]   device_temp,
    input  wire  [27:0]   app_addr,
    input  wire  [2:0]    app_cmd,
    input  wire           app_en,
    output wire           app_rdy,
    input  wire  [127:0]  app_wdf_data,
    input  wire  [15:0]   app_wdf_mask,
    input  wire           app_wdf_wren,
    input  wire           app_wdf_end,
    output wire           app_wdf_rdy,
    output wire  [127:0]  app_rd_data,
    output wire           app_rd_data_end,
    output wire           app_rd_data_valid,
    input  wire           app_sr_req,
    input  wire           app_ref_req,
    input  wire           app_zq_req,
    output wire           app_sr_active,
    output wire           app_ref_ack,
    output wire           app_zq_ack
);
    logic          r_ui_clk = 1'b0;
    logic          r_ui_rst = 1'b1, r_calib = 1'b0;
    logic [127:0]  mem [logic [23:0]];
    int            calib_count = 200;
    always #5 r_ui_clk = ~r_ui_clk;             // 100 MHz from its own MMCM

    always @(posedge r_ui_clk) begin
        if (!sys_rst) begin
            r_ui_rst <= 1'b1;  r_calib <= 1'b0;  calib_count <= 200;
        end
        else begin
            r_ui_rst <= (calib_count > 190);
            if (calib_count > 0) calib_count <= calib_count - 1;
            else r_calib <= 1'b1;
        end
    end
    assign ui_clk = r_ui_clk;  assign ui_clk_sync_rst = r_ui_rst;  assign init_calib_complete = r_calib;
    assign ddr3_dq = 'z;  assign ddr3_dqs_p = 'z;  assign ddr3_dqs_n = 'z;
    assign ddr3_addr = '0;  assign ddr3_ba = '0;  assign ddr3_dm = '0;
    assign {ddr3_ras_n, ddr3_cas_n, ddr3_we_n} = '1;
    assign ddr3_reset_n = 1'b0;  assign ddr3_cke = 1'b0;  assign ddr3_odt = 1'b0;
    assign ddr3_ck_p = 1'b0;     assign ddr3_ck_n = 1'b1;
    assign device_temp   = 12'h9C4;
    assign app_sr_active = 1'b0;  assign app_ref_ack = 1'b0;  assign app_zq_ack = 1'b0;
    assign app_rd_data_end = app_rd_data_valid;

    wire           w_wr, w_rd;
    wire  [27:0]   w_adr;
    wire  [127:0]  w_dat;
    wire  [15:0]   w_mask;
    logic [127:0]  r_rdat;
    qk7_ui_model u_ui
    (   .i_clk(r_ui_clk), .i_rst_n(r_calib), .i_app_addr(app_addr), .i_app_cmd(app_cmd),
        .i_app_en(app_en), .o_app_rdy(app_rdy), .i_app_wdf_data(app_wdf_data),
        .i_app_wdf_mask(app_wdf_mask), .i_app_wdf_wren(app_wdf_wren),
        .i_app_wdf_end(app_wdf_end), .o_app_wdf_rdy(app_wdf_rdy),
        .o_app_rd_data(app_rd_data), .o_app_rd_data_valid(app_rd_data_valid),
        .o_mem_wr(w_wr), .o_mem_rd(w_rd), .o_mem_adr(w_adr), .o_mem_wdat(w_dat),
        .o_mem_mask(w_mask), .i_mem_rdat(r_rdat));
    always @(posedge r_ui_clk) begin
        automatic logic [127:0] old;
        old = mem.exists(w_adr[27:4]) != 0 ? mem[w_adr[27:4]] : 128'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF_DEAD_BEEF;
        if (w_rd) r_rdat <= old;
        if (w_wr) begin
            for (int i = 0; i < 16; i++) if (!w_mask[i]) old[8*i +: 8] = w_dat[8*i +: 8];
            mem[w_adr[27:4]] = old;
        end
    end
    wire w_unused = &{1'b0, sys_clk_i, app_sr_req, app_ref_req, app_zq_req};
endmodule : ddr3_mig
`default_nettype wire
