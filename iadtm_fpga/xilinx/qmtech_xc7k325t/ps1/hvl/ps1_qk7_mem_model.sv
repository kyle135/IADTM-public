//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_mem_model.sv
//  Module:      qk7_ddr3_hp (simulation stand-in)
//  Description:
//      For the PS1's board bench (ps1_qk7_tb.sv), in place of hdl/qk7_ddr3_hp.sv: the same
//      module name and ports, with the memory port's bridge and the timed DDR3 controller
//      model behind them, but the bytes in two arrays the bench can reach: u_mem.mem (main
//      RAM, BIOS and sound RAM, from 0100_0000h) and u_vmem.mem (VRAM, from 0180_0000h),
//      64-bit words. The bench writes r_gpio, as make gpio does.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_ps7_words #(parameter int WORDS = 1) ();
    logic [63:0] mem [0:WORDS-1];
    initial for (int i = 0; i < WORDS; i++) mem[i] = 64'd0;
endmodule : ps1_ps7_words

module qk7_ddr3_hp
#(  parameter bit HP2 = 1'b0                    // 1: the third port is there (the Saturn's)
)
(   input  wire           i_aclk,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP0's stand-in (i_aclk)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp0_araddr,         // Byte address (bits 27:0 used)
    input  wire  [5:0]    i_hp0_arid,
    input  wire  [3:0]    i_hp0_arlen,          // Beats - 1 (AXI3: up to 16)
    input  wire  [1:0]    i_hp0_arsize,         // 2'b11: 8 bytes a beat
    input  wire  [1:0]    i_hp0_arburst,        // 2'b01 INCR
    input  wire           i_hp0_arvalid,
    output wire           o_hp0_arready,
    output wire  [63:0]   o_hp0_rdata,
    output wire  [5:0]    o_hp0_rid,
    output wire  [1:0]    o_hp0_rresp,
    output wire           o_hp0_rlast,
    output wire           o_hp0_rvalid,
    input  wire           i_hp0_rready,
    input  wire  [31:0]   i_hp0_awaddr,
    input  wire  [5:0]    i_hp0_awid,
    input  wire  [3:0]    i_hp0_awlen,
    input  wire  [1:0]    i_hp0_awsize,
    input  wire  [1:0]    i_hp0_awburst,
    input  wire           i_hp0_awvalid,
    output wire           o_hp0_awready,
    input  wire  [63:0]   i_hp0_wdata,
    input  wire  [5:0]    i_hp0_wid,            // Not used: data comes in address order
    input  wire  [7:0]    i_hp0_wstrb,
    input  wire           i_hp0_wlast,
    input  wire           i_hp0_wvalid,
    output wire           o_hp0_wready,
    output wire  [5:0]    o_hp0_bid,
    output wire  [1:0]    o_hp0_bresp,
    output wire           o_hp0_bvalid,
    input  wire           i_hp0_bready,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP1's stand-in (i_aclk)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp1_araddr,
    input  wire  [5:0]    i_hp1_arid,
    input  wire  [3:0]    i_hp1_arlen,
    input  wire  [1:0]    i_hp1_arsize,
    input  wire  [1:0]    i_hp1_arburst,
    input  wire           i_hp1_arvalid,
    output wire           o_hp1_arready,
    output wire  [63:0]   o_hp1_rdata,
    output wire  [5:0]    o_hp1_rid,
    output wire  [1:0]    o_hp1_rresp,
    output wire           o_hp1_rlast,
    output wire           o_hp1_rvalid,
    input  wire           i_hp1_rready,
    input  wire  [31:0]   i_hp1_awaddr,
    input  wire  [5:0]    i_hp1_awid,
    input  wire  [3:0]    i_hp1_awlen,
    input  wire  [1:0]    i_hp1_awsize,
    input  wire  [1:0]    i_hp1_awburst,
    input  wire           i_hp1_awvalid,
    output wire           o_hp1_awready,
    input  wire  [63:0]   i_hp1_wdata,
    input  wire  [5:0]    i_hp1_wid,
    input  wire  [7:0]    i_hp1_wstrb,
    input  wire           i_hp1_wlast,
    input  wire           i_hp1_wvalid,
    output wire           o_hp1_wready,
    output wire  [5:0]    o_hp1_bid,
    output wire  [1:0]    o_hp1_bresp,
    output wire           o_hp1_bvalid,
    input  wire           i_hp1_bready,
    //------------------------------------------//---------------------------------------
    // S_AXI_HP2's stand-in (i_aclk)            // Only with HP2 = 1
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_hp2_araddr,
    input  wire  [5:0]    i_hp2_arid,
    input  wire  [3:0]    i_hp2_arlen,
    input  wire  [1:0]    i_hp2_arsize,
    input  wire  [1:0]    i_hp2_arburst,
    input  wire           i_hp2_arvalid,
    output wire           o_hp2_arready,
    output wire  [63:0]   o_hp2_rdata,
    output wire  [5:0]    o_hp2_rid,
    output wire  [1:0]    o_hp2_rresp,
    output wire           o_hp2_rlast,
    output wire           o_hp2_rvalid,
    input  wire           i_hp2_rready,
    input  wire  [31:0]   i_hp2_awaddr,
    input  wire  [5:0]    i_hp2_awid,
    input  wire  [3:0]    i_hp2_awlen,
    input  wire  [1:0]    i_hp2_awsize,
    input  wire  [1:0]    i_hp2_awburst,
    input  wire           i_hp2_awvalid,
    output wire           o_hp2_awready,
    input  wire  [63:0]   i_hp2_wdata,
    input  wire  [5:0]    i_hp2_wid,
    input  wire  [7:0]    i_hp2_wstrb,
    input  wire           i_hp2_wlast,
    input  wire           i_hp2_wvalid,
    output wire           o_hp2_wready,
    output wire  [5:0]    o_hp2_bid,
    output wire  [1:0]    o_hp2_bresp,
    output wire           o_hp2_bvalid,
    input  wire           i_hp2_bready,
    output wire           o_fclk_resetn,
    input  wire  [63:0]   i_gpio,
    output wire  [63:0]   o_gpio,
    input  wire           i_clk_200,
    input  wire           i_mig_rst_n,
    output wire           o_err,
    inout  wire  [15:0]   ddr3_dq,
    inout  wire  [1:0]    ddr3_dqs_p,
    inout  wire  [1:0]    ddr3_dqs_n,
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
    output wire  [0:0]    ddr3_odt
);
    logic [63:0] r_gpio = '0;                   // The bench writes it
    assign o_gpio = r_gpio;

    logic r_ui_clk = 1'b0;                      // 100 MHz, drifting against i_aclk
    always #5 r_ui_clk = ~r_ui_clk;
    logic [9:0] r_por = '0;                     // Stands for the calibration
    logic [3:0] r_a_rst = '0;
    always @(posedge r_ui_clk) if (!r_por[9]) r_por <= r_por + 10'd1;
    always @(posedge i_aclk) r_a_rst <= {r_a_rst[2:0], r_por[9]};
    assign o_fclk_resetn = r_a_rst[3];

    wire  [27:0]  app_addr;
    wire  [2:0]   app_cmd;
    wire          app_en, app_rdy, wdf_wren, wdf_end, wdf_rdy, rd_valid, port_err;
    wire  [127:0] wdf_data, rd_data, m_wdat;
    wire  [15:0]  wdf_mask, m_mask;
    wire          m_wr, m_rd;
    wire  [27:0]  m_adr;
    logic [127:0] r_rdat;

    qk7_hp_bridge #(.HP2(HP2)) u_bridge
    (   .i_aclk(i_aclk), .i_arst_n(r_a_rst[3]), .i_clk(r_ui_clk), .i_rst_n(r_por[9]),
        .o_err(port_err),
        .i_hp0_araddr(i_hp0_araddr), .i_hp0_arid(i_hp0_arid), .i_hp0_arlen(i_hp0_arlen),
        .i_hp0_arsize(i_hp0_arsize), .i_hp0_arburst(i_hp0_arburst), .i_hp0_arvalid(i_hp0_arvalid),
        .o_hp0_arready(o_hp0_arready), .o_hp0_rdata(o_hp0_rdata), .o_hp0_rid(o_hp0_rid),
        .o_hp0_rresp(o_hp0_rresp), .o_hp0_rlast(o_hp0_rlast), .o_hp0_rvalid(o_hp0_rvalid),
        .i_hp0_rready(i_hp0_rready), .i_hp0_awaddr(i_hp0_awaddr), .i_hp0_awid(i_hp0_awid),
        .i_hp0_awlen(i_hp0_awlen), .i_hp0_awsize(i_hp0_awsize), .i_hp0_awburst(i_hp0_awburst),
        .i_hp0_awvalid(i_hp0_awvalid), .o_hp0_awready(o_hp0_awready), .i_hp0_wdata(i_hp0_wdata),
        .i_hp0_wid(i_hp0_wid), .i_hp0_wstrb(i_hp0_wstrb), .i_hp0_wlast(i_hp0_wlast),
        .i_hp0_wvalid(i_hp0_wvalid), .o_hp0_wready(o_hp0_wready), .o_hp0_bid(o_hp0_bid),
        .o_hp0_bresp(o_hp0_bresp), .o_hp0_bvalid(o_hp0_bvalid), .i_hp0_bready(i_hp0_bready),
        .i_hp1_araddr(i_hp1_araddr), .i_hp1_arid(i_hp1_arid), .i_hp1_arlen(i_hp1_arlen),
        .i_hp1_arsize(i_hp1_arsize), .i_hp1_arburst(i_hp1_arburst), .i_hp1_arvalid(i_hp1_arvalid),
        .o_hp1_arready(o_hp1_arready), .o_hp1_rdata(o_hp1_rdata), .o_hp1_rid(o_hp1_rid),
        .o_hp1_rresp(o_hp1_rresp), .o_hp1_rlast(o_hp1_rlast), .o_hp1_rvalid(o_hp1_rvalid),
        .i_hp1_rready(i_hp1_rready), .i_hp1_awaddr(i_hp1_awaddr), .i_hp1_awid(i_hp1_awid),
        .i_hp1_awlen(i_hp1_awlen), .i_hp1_awsize(i_hp1_awsize), .i_hp1_awburst(i_hp1_awburst),
        .i_hp1_awvalid(i_hp1_awvalid), .o_hp1_awready(o_hp1_awready), .i_hp1_wdata(i_hp1_wdata),
        .i_hp1_wid(i_hp1_wid), .i_hp1_wstrb(i_hp1_wstrb), .i_hp1_wlast(i_hp1_wlast),
        .i_hp1_wvalid(i_hp1_wvalid), .o_hp1_wready(o_hp1_wready), .o_hp1_bid(o_hp1_bid),
        .o_hp1_bresp(o_hp1_bresp), .o_hp1_bvalid(o_hp1_bvalid), .i_hp1_bready(i_hp1_bready),
        .i_hp2_araddr(i_hp2_araddr), .i_hp2_arid(i_hp2_arid), .i_hp2_arlen(i_hp2_arlen),
        .i_hp2_arsize(i_hp2_arsize), .i_hp2_arburst(i_hp2_arburst), .i_hp2_arvalid(i_hp2_arvalid),
        .o_hp2_arready(o_hp2_arready), .o_hp2_rdata(o_hp2_rdata), .o_hp2_rid(o_hp2_rid),
        .o_hp2_rresp(o_hp2_rresp), .o_hp2_rlast(o_hp2_rlast), .o_hp2_rvalid(o_hp2_rvalid),
        .i_hp2_rready(i_hp2_rready), .i_hp2_awaddr(i_hp2_awaddr), .i_hp2_awid(i_hp2_awid),
        .i_hp2_awlen(i_hp2_awlen), .i_hp2_awsize(i_hp2_awsize), .i_hp2_awburst(i_hp2_awburst),
        .i_hp2_awvalid(i_hp2_awvalid), .o_hp2_awready(o_hp2_awready), .i_hp2_wdata(i_hp2_wdata),
        .i_hp2_wid(i_hp2_wid), .i_hp2_wstrb(i_hp2_wstrb), .i_hp2_wlast(i_hp2_wlast),
        .i_hp2_wvalid(i_hp2_wvalid), .o_hp2_wready(o_hp2_wready), .o_hp2_bid(o_hp2_bid),
        .o_hp2_bresp(o_hp2_bresp), .o_hp2_bvalid(o_hp2_bvalid), .i_hp2_bready(i_hp2_bready),
        .i_jt_valid(1'b0), .i_jt_we(1'b0), .i_jt_adr('0), .i_jt_wdat('0), .o_jt_ready(),
        .o_jt_rvalid(), .o_jt_rdat(),
        .o_app_addr(app_addr), .o_app_cmd(app_cmd), .o_app_en(app_en), .i_app_rdy(app_rdy),
        .o_app_wdf_data(wdf_data), .o_app_wdf_mask(wdf_mask), .o_app_wdf_wren(wdf_wren),
        .o_app_wdf_end(wdf_end), .i_app_wdf_rdy(wdf_rdy), .i_app_rd_data(rd_data),
        .i_app_rd_data_valid(rd_valid));

    qk7_ui_model u_ui
    (   .i_clk(r_ui_clk), .i_rst_n(r_por[9]), .i_app_addr(app_addr), .i_app_cmd(app_cmd),
        .i_app_en(app_en), .o_app_rdy(app_rdy), .i_app_wdf_data(wdf_data),
        .i_app_wdf_mask(wdf_mask), .i_app_wdf_wren(wdf_wren), .i_app_wdf_end(wdf_end),
        .o_app_wdf_rdy(wdf_rdy), .o_app_rd_data(rd_data), .o_app_rd_data_valid(rd_valid),
        .o_mem_wr(m_wr), .o_mem_rd(m_rd), .o_mem_adr(m_adr), .o_mem_wdat(m_wdat),
        .o_mem_mask(m_mask), .i_mem_rdat(r_rdat));

    ps1_ps7_words #(.WORDS(1 << 20)) u_mem ();
    ps1_ps7_words #(.WORDS(1 << 17)) u_vmem ();
    wire         w_vram = (m_adr[27:20] == 8'h18);
    wire         w_main = (m_adr[27:23] == 5'h02);
    wire  [18:0] w_wm   = m_adr[22:4];
    wire  [15:0] w_wv   = m_adr[19:4];
    int          n_bad  = 0;
    always @(posedge r_ui_clk) begin
        if ((m_wr || m_rd) && !w_vram && !w_main) begin
            n_bad++;
            if (n_bad < 10) $error("qk7_ddr3_hp: %h is in neither memory", m_adr);
        end
        if (m_wr) for (int i = 0; i < 8; i++) begin
            if (w_main && !m_mask[i])     u_mem.mem[{w_wm, 1'b0}][8*i +: 8]  <= m_wdat[8*i +: 8];
            if (w_main && !m_mask[8 + i]) u_mem.mem[{w_wm, 1'b1}][8*i +: 8]  <= m_wdat[64 + 8*i +: 8];
            if (w_vram && !m_mask[i])     u_vmem.mem[{w_wv, 1'b0}][8*i +: 8] <= m_wdat[8*i +: 8];
            if (w_vram && !m_mask[8 + i]) u_vmem.mem[{w_wv, 1'b1}][8*i +: 8] <= m_wdat[64 + 8*i +: 8];
        end
        if (m_rd) r_rdat <= w_vram ? {u_vmem.mem[{w_wv, 1'b1}], u_vmem.mem[{w_wv, 1'b0}]}
                                   : {u_mem.mem[{w_wm, 1'b1}], u_mem.mem[{w_wm, 1'b0}]};
    end

    final begin
        $display("memory port: controller: %0d reads, %0d writes, %0d clocks refused, %0d refreshes",
                 u_ui.n_rd, u_ui.n_wr, u_ui.n_refused, u_ui.n_refresh);
        if (u_ui.errors != 0 || n_bad != 0 || port_err)
            $display("FAIL: memory port: %0d controller faults, %0d bad addresses, port error %b",
                     u_ui.errors, n_bad, port_err);
        else
            $display("PASS: memory port: no fault at the controller");
    end
    assign o_err = port_err;
    wire w_unused = &{1'b0, i_gpio, i_clk_200, i_mig_rst_n};
endmodule : qk7_ddr3_hp
`default_nettype wire
