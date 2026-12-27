//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_port_harness.sv
//  Module:      qk7_port_harness
//  Description:
//      For simulation: what the stand-ins in this folder share. One AXI3 slave made of the
//      board's real memory port (qk7_hp_bridge, both clocks) on the timed model of the
//      DDR3 controller (qk7_ui_model); the memory's bytes are the stand-in's own, through
//      o_mem_*. The user clock is 100 MHz (99 with +UI_SLOW, so the two clocks drift).
//      HP says which of the two ports the console has. +OTHER keeps the other port busy
//      with qk7_axi_traffic, in its own 64 KB near the top of the 256 MB, and checks it:
//      with it every console bench is also a test of both ports at once.
//      At the end it prints the latency the console saw and one PASS or FAIL line of its
//      own; a run counts only with both that line and the bench's.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module qk7_port_harness
#(  parameter int         HP = 0
)  (input  wire           i_aclk,
    input  wire           i_rst_n,              // The console's reset of its memory model
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,
    input  wire  [1:0]    i_arsize,
    input  wire  [1:0]    i_arburst,
    input  wire           i_arvalid,
    output wire           o_arready,
    output wire  [63:0]   o_rdata,
    output wire  [5:0]    o_rid,
    output wire  [1:0]    o_rresp,
    output wire           o_rlast,
    output wire           o_rvalid,
    input  wire           i_rready,
    input  wire  [31:0]   i_awaddr,
    input  wire  [5:0]    i_awid,
    input  wire  [3:0]    i_awlen,
    input  wire  [1:0]    i_awsize,
    input  wire  [1:0]    i_awburst,
    input  wire           i_awvalid,
    output wire           o_awready,
    input  wire  [63:0]   i_wdata,
    input  wire  [5:0]    i_wid,
    input  wire  [7:0]    i_wstrb,
    input  wire           i_wlast,
    input  wire           i_wvalid,
    output wire           o_wready,
    output wire  [5:0]    o_bid,
    output wire  [1:0]    o_bresp,
    output wire           o_bvalid,
    input  wire           i_bready,
    // The memory (o_mclk): as qk7_ui_model
    output wire           o_mclk,
    output wire           o_mem_wr,
    output wire           o_mem_rd,
    output wire  [27:0]   o_mem_adr,
    output wire  [127:0]  o_mem_wdat,
    output wire  [15:0]   o_mem_mask,
    input  wire  [127:0]  i_mem_rdat
);
    localparam logic [27:0] OTHER = 28'hF00_0000;

    logic        r_ui_clk = 1'b0;
    real         half = 5.0;
    bit          other = 1'b0;
    initial begin
        if ($test$plusargs("UI_SLOW")) half = 5.05;
        other = $test$plusargs("OTHER");
        forever #(half) r_ui_clk = ~r_ui_clk;
    end

    // Resets as in qk7_ddr3_hp: the user side first, then the console's
    logic [3:0]  r_ui_rst = '0, r_a_rst = '0;
    always @(posedge r_ui_clk) r_ui_rst <= i_rst_n ? {r_ui_rst[2:0], 1'b1} : '0;
    always @(posedge i_aclk)   r_a_rst  <= r_ui_rst[3] ? {r_a_rst[2:0], 1'b1} : '0;
    wire         w_ui_rst_n = r_ui_rst[3];
    wire         w_a_rst_n  = r_a_rst[3];

    wire  [31:0]   c_araddr;
    wire  [5:0]    c_arid;
    wire  [3:0]    c_arlen;
    wire  [1:0]    c_arsize;
    wire  [1:0]    c_arburst;
    wire           c_arvalid;
    wire           c_arready;
    wire  [63:0]   c_rdata;
    wire  [5:0]    c_rid;
    wire  [1:0]    c_rresp;
    wire           c_rlast;
    wire           c_rvalid;
    wire           c_rready;
    wire  [31:0]   c_awaddr;
    wire  [5:0]    c_awid;
    wire  [3:0]    c_awlen;
    wire  [1:0]    c_awsize;
    wire  [1:0]    c_awburst;
    wire           c_awvalid;
    wire           c_awready;
    wire  [63:0]   c_wdata;
    wire  [5:0]    c_wid;
    wire  [7:0]    c_wstrb;
    wire           c_wlast;
    wire           c_wvalid;
    wire           c_wready;
    wire  [5:0]    c_bid;
    wire  [1:0]    c_bresp;
    wire           c_bvalid;
    wire           c_bready;
    wire  [31:0]   t_araddr;
    wire  [5:0]    t_arid;
    wire  [3:0]    t_arlen;
    wire  [1:0]    t_arsize;
    wire  [1:0]    t_arburst;
    wire           t_arvalid;
    wire           t_arready;
    wire  [63:0]   t_rdata;
    wire  [5:0]    t_rid;
    wire  [1:0]    t_rresp;
    wire           t_rlast;
    wire           t_rvalid;
    wire           t_rready;
    wire  [31:0]   t_awaddr;
    wire  [5:0]    t_awid;
    wire  [3:0]    t_awlen;
    wire  [1:0]    t_awsize;
    wire  [1:0]    t_awburst;
    wire           t_awvalid;
    wire           t_awready;
    wire  [63:0]   t_wdata;
    wire  [5:0]    t_wid;
    wire  [7:0]    t_wstrb;
    wire           t_wlast;
    wire           t_wvalid;
    wire           t_wready;
    wire  [5:0]    t_bid;
    wire  [1:0]    t_bresp;
    wire           t_bvalid;
    wire           t_bready;

    // The console's port and the traffic's
    assign c_araddr = i_araddr;
    assign c_arid = i_arid;
    assign c_arlen = i_arlen;
    assign c_arsize = i_arsize;
    assign c_arburst = i_arburst;
    assign c_arvalid = i_arvalid;
    assign o_arready = c_arready;
    assign o_rdata = c_rdata;
    assign o_rid = c_rid;
    assign o_rresp = c_rresp;
    assign o_rlast = c_rlast;
    assign o_rvalid = c_rvalid;
    assign c_rready = i_rready;
    assign c_awaddr = i_awaddr;
    assign c_awid = i_awid;
    assign c_awlen = i_awlen;
    assign c_awsize = i_awsize;
    assign c_awburst = i_awburst;
    assign c_awvalid = i_awvalid;
    assign o_awready = c_awready;
    assign c_wdata = i_wdata;
    assign c_wid = i_wid;
    assign c_wstrb = i_wstrb;
    assign c_wlast = i_wlast;
    assign c_wvalid = i_wvalid;
    assign o_wready = c_wready;
    assign o_bid = c_bid;
    assign o_bresp = c_bresp;
    assign o_bvalid = c_bvalid;
    assign c_bready = i_bready;

    wire         w_t_idle;
    qk7_axi_traffic #(.BASE({4'd0, OTHER})) u_traffic
    (   .i_clk(i_aclk), .i_rst_n(w_a_rst_n), .i_run(other), .o_idle(w_t_idle),
        .o_araddr(t_araddr), .o_arid(t_arid), .o_arlen(t_arlen),
        .o_arsize(t_arsize), .o_arburst(t_arburst), .o_arvalid(t_arvalid),
        .i_arready(t_arready), .i_rdata(t_rdata), .i_rid(t_rid),
        .i_rresp(t_rresp), .i_rlast(t_rlast), .i_rvalid(t_rvalid),
        .o_rready(t_rready), .o_awaddr(t_awaddr), .o_awid(t_awid),
        .o_awlen(t_awlen), .o_awsize(t_awsize), .o_awburst(t_awburst),
        .o_awvalid(t_awvalid), .i_awready(t_awready), .o_wdata(t_wdata),
        .o_wid(t_wid), .o_wstrb(t_wstrb), .o_wlast(t_wlast),
        .o_wvalid(t_wvalid), .i_wready(t_wready), .i_bid(t_bid),
        .i_bresp(t_bresp), .i_bvalid(t_bvalid), .o_bready(t_bready));

    wire  [27:0]  app_addr;
    wire  [2:0]   app_cmd;
    wire          app_en, app_rdy, wdf_wren, wdf_end, wdf_rdy, rd_valid, port_err;
    wire  [127:0] wdf_data, rd_data;
    wire  [15:0]  wdf_mask;
    if (HP == 0) begin : GEN_HP0
        qk7_hp_bridge u_bridge
        (   .i_aclk(i_aclk), .i_arst_n(w_a_rst_n), .i_clk(r_ui_clk), .i_rst_n(w_ui_rst_n),
            .o_err(port_err),
            .i_hp0_araddr(c_araddr), .i_hp0_arid(c_arid), .i_hp0_arlen(c_arlen),
            .i_hp0_arsize(c_arsize), .i_hp0_arburst(c_arburst), .i_hp0_arvalid(c_arvalid),
            .o_hp0_arready(c_arready), .o_hp0_rdata(c_rdata), .o_hp0_rid(c_rid),
            .o_hp0_rresp(c_rresp), .o_hp0_rlast(c_rlast), .o_hp0_rvalid(c_rvalid),
            .i_hp0_rready(c_rready), .i_hp0_awaddr(c_awaddr), .i_hp0_awid(c_awid),
            .i_hp0_awlen(c_awlen), .i_hp0_awsize(c_awsize), .i_hp0_awburst(c_awburst),
            .i_hp0_awvalid(c_awvalid), .o_hp0_awready(c_awready), .i_hp0_wdata(c_wdata),
            .i_hp0_wid(c_wid), .i_hp0_wstrb(c_wstrb), .i_hp0_wlast(c_wlast),
            .i_hp0_wvalid(c_wvalid), .o_hp0_wready(c_wready), .o_hp0_bid(c_bid),
            .o_hp0_bresp(c_bresp), .o_hp0_bvalid(c_bvalid), .i_hp0_bready(c_bready),
            .i_hp1_araddr(t_araddr), .i_hp1_arid(t_arid), .i_hp1_arlen(t_arlen),
            .i_hp1_arsize(t_arsize), .i_hp1_arburst(t_arburst), .i_hp1_arvalid(t_arvalid),
            .o_hp1_arready(t_arready), .o_hp1_rdata(t_rdata), .o_hp1_rid(t_rid),
            .o_hp1_rresp(t_rresp), .o_hp1_rlast(t_rlast), .o_hp1_rvalid(t_rvalid),
            .i_hp1_rready(t_rready), .i_hp1_awaddr(t_awaddr), .i_hp1_awid(t_awid),
            .i_hp1_awlen(t_awlen), .i_hp1_awsize(t_awsize), .i_hp1_awburst(t_awburst),
            .i_hp1_awvalid(t_awvalid), .o_hp1_awready(t_awready), .i_hp1_wdata(t_wdata),
            .i_hp1_wid(t_wid), .i_hp1_wstrb(t_wstrb), .i_hp1_wlast(t_wlast),
            .i_hp1_wvalid(t_wvalid), .o_hp1_wready(t_wready), .o_hp1_bid(t_bid),
            .o_hp1_bresp(t_bresp), .o_hp1_bvalid(t_bvalid), .i_hp1_bready(t_bready),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
            .i_jt_valid(1'b0), .i_jt_we(1'b0), .i_jt_adr('0), .i_jt_wdat('0), .o_jt_ready(),
            .o_jt_rvalid(), .o_jt_rdat(),
            .o_app_addr(app_addr), .o_app_cmd(app_cmd), .o_app_en(app_en), .i_app_rdy(app_rdy),
            .o_app_wdf_data(wdf_data), .o_app_wdf_mask(wdf_mask), .o_app_wdf_wren(wdf_wren),
            .o_app_wdf_end(wdf_end), .i_app_wdf_rdy(wdf_rdy), .i_app_rd_data(rd_data),
            .i_app_rd_data_valid(rd_valid));
    end
    if (HP == 1) begin : GEN_HP1
        qk7_hp_bridge u_bridge
        (   .i_aclk(i_aclk), .i_arst_n(w_a_rst_n), .i_clk(r_ui_clk), .i_rst_n(w_ui_rst_n),
            .o_err(port_err),
            .i_hp0_araddr(t_araddr), .i_hp0_arid(t_arid), .i_hp0_arlen(t_arlen),
            .i_hp0_arsize(t_arsize), .i_hp0_arburst(t_arburst), .i_hp0_arvalid(t_arvalid),
            .o_hp0_arready(t_arready), .o_hp0_rdata(t_rdata), .o_hp0_rid(t_rid),
            .o_hp0_rresp(t_rresp), .o_hp0_rlast(t_rlast), .o_hp0_rvalid(t_rvalid),
            .i_hp0_rready(t_rready), .i_hp0_awaddr(t_awaddr), .i_hp0_awid(t_awid),
            .i_hp0_awlen(t_awlen), .i_hp0_awsize(t_awsize), .i_hp0_awburst(t_awburst),
            .i_hp0_awvalid(t_awvalid), .o_hp0_awready(t_awready), .i_hp0_wdata(t_wdata),
            .i_hp0_wid(t_wid), .i_hp0_wstrb(t_wstrb), .i_hp0_wlast(t_wlast),
            .i_hp0_wvalid(t_wvalid), .o_hp0_wready(t_wready), .o_hp0_bid(t_bid),
            .o_hp0_bresp(t_bresp), .o_hp0_bvalid(t_bvalid), .i_hp0_bready(t_bready),
            .i_hp1_araddr(c_araddr), .i_hp1_arid(c_arid), .i_hp1_arlen(c_arlen),
            .i_hp1_arsize(c_arsize), .i_hp1_arburst(c_arburst), .i_hp1_arvalid(c_arvalid),
            .o_hp1_arready(c_arready), .o_hp1_rdata(c_rdata), .o_hp1_rid(c_rid),
            .o_hp1_rresp(c_rresp), .o_hp1_rlast(c_rlast), .o_hp1_rvalid(c_rvalid),
            .i_hp1_rready(c_rready), .i_hp1_awaddr(c_awaddr), .i_hp1_awid(c_awid),
            .i_hp1_awlen(c_awlen), .i_hp1_awsize(c_awsize), .i_hp1_awburst(c_awburst),
            .i_hp1_awvalid(c_awvalid), .o_hp1_awready(c_awready), .i_hp1_wdata(c_wdata),
            .i_hp1_wid(c_wid), .i_hp1_wstrb(c_wstrb), .i_hp1_wlast(c_wlast),
            .i_hp1_wvalid(c_wvalid), .o_hp1_wready(c_wready), .o_hp1_bid(c_bid),
            .o_hp1_bresp(c_bresp), .o_hp1_bvalid(c_bvalid), .i_hp1_bready(c_bready),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
            .i_jt_valid(1'b0), .i_jt_we(1'b0), .i_jt_adr('0), .i_jt_wdat('0), .o_jt_ready(),
            .o_jt_rvalid(), .o_jt_rdat(),
            .o_app_addr(app_addr), .o_app_cmd(app_cmd), .o_app_en(app_en), .i_app_rdy(app_rdy),
            .o_app_wdf_data(wdf_data), .o_app_wdf_mask(wdf_mask), .o_app_wdf_wren(wdf_wren),
            .o_app_wdf_end(wdf_end), .i_app_wdf_rdy(wdf_rdy), .i_app_rd_data(rd_data),
            .i_app_rd_data_valid(rd_valid));
    end

    wire          m_wr, m_rd;
    wire  [27:0]  m_adr;
    wire  [127:0] m_wdat;
    wire  [15:0]  m_mask;
    logic [127:0] r_other_rdat;
    logic         r_other_rd;
    qk7_ui_model u_ui
    (   .i_clk(r_ui_clk), .i_rst_n(w_ui_rst_n), .i_app_addr(app_addr), .i_app_cmd(app_cmd),
        .i_app_en(app_en), .o_app_rdy(app_rdy), .i_app_wdf_data(wdf_data),
        .i_app_wdf_mask(wdf_mask), .i_app_wdf_wren(wdf_wren), .i_app_wdf_end(wdf_end),
        .o_app_wdf_rdy(wdf_rdy), .o_app_rd_data(rd_data), .o_app_rd_data_valid(rd_valid),
        .o_mem_wr(m_wr), .o_mem_rd(m_rd), .o_mem_adr(m_adr), .o_mem_wdat(m_wdat),
        .o_mem_mask(m_mask), .i_mem_rdat(r_other_rd ? r_other_rdat : i_mem_rdat));

    // The traffic's memory is here, the console's in the stand-in
    logic [127:0] other_mem [0:4095];
    wire          w_other = (m_adr[27:16] == OTHER[27:16]);
    always @(posedge r_ui_clk) begin
        r_other_rd   <= w_other;
        r_other_rdat <= other_mem[m_adr[15:4]];
        if (m_wr && w_other)
            for (int i = 0; i < 16; i++)
                if (!m_mask[i]) other_mem[m_adr[15:4]][8*i +: 8] <= m_wdat[8*i +: 8];
    end
    assign o_mclk     = r_ui_clk;
    assign o_mem_wr   = m_wr & ~w_other;
    assign o_mem_rd   = m_rd & ~w_other;
    assign o_mem_adr  = m_adr;
    assign o_mem_wdat = m_wdat;
    assign o_mem_mask = m_mask;

    // AXI's rule for this side: a VALID stays, with what it carries, until its READY
    logic        r_rwait = 1'b0, r_bwait = 1'b0;
    logic [72:0] r_rhold;
    logic [7:0]  r_bhold;
    int          hold_errors = 0;
    always @(posedge i_aclk) if (w_a_rst_n) begin
        if (r_rwait && !(o_rvalid && {o_rdata, o_rid, o_rresp, o_rlast} == r_rhold)) hold_errors++;
        if (r_bwait && !(o_bvalid && {o_bid, o_bresp} == r_bhold)) hold_errors++;
        r_rwait <= o_rvalid & ~i_rready;  r_rhold <= {o_rdata, o_rid, o_rresp, o_rlast};
        r_bwait <= o_bvalid & ~i_bready;  r_bhold <= {o_bid, o_bresp};
    end

    // Latency as the console sees it: AR taken to the first beat, in i_aclk clocks
    int          lat_n = 0, lat_min = 1 << 30, lat_max = 0, a_now = 0;
    longint      lat_sum = 0;
    int          ar_at [$];
    bit          r_first = 1'b1;
    always @(posedge i_aclk) begin
        a_now <= a_now + 1;
        if (i_arvalid && o_arready) ar_at.push_back(a_now);
        if (o_rvalid && i_rready) begin
            if (r_first && ar_at.size() > 0) begin
                automatic int l = a_now - ar_at.pop_front();
                lat_n++;  lat_sum += longint'(l);
                if (l < lat_min) lat_min = l;
                if (l > lat_max) lat_max = l;
            end
            r_first <= o_rlast;
        end
    end

    final begin
        if (lat_n > 0)
            $display("memory port: %0d reads, first beat after %0d to %0d clocks, mean %.2f; controller: %0d reads, %0d writes, %0d clocks refused, %0d refreshes; other port: %0d reads, %0d writes",
                     lat_n, lat_min, lat_max, real'(lat_sum) / lat_n, u_ui.n_rd, u_ui.n_wr,
                     u_ui.n_refused, u_ui.n_refresh, u_traffic.n_rd, u_traffic.n_wr);
        if (u_ui.errors != 0 || u_traffic.errors != 0 || hold_errors != 0 || port_err)
            $display("FAIL: memory port: %0d controller, %0d traffic, %0d VALID faults, port error %b",
                     u_ui.errors, u_traffic.errors, hold_errors, port_err);
        else
            $display("PASS: memory port: no fault at the controller, the other port or in AXI's rules");
    end
endmodule : qk7_port_harness
`default_nettype wire
