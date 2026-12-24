//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_axi_hp_model.sv
//  Module:      ss_axi_hp_model
//  Description:
//      The Saturn's model of S_AXI_HP1, VDP1's port
//      (iadtm_ip/units/consoles/ss/hvl/ss_axi_hp_model.sv), with this board's memory port
//      in it: same name, ports, parameters, mem and counts, compiled in its place. RLAT,
//      WLAT, JITTER and DEPTH do nothing.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_axi_hp_model
#(  parameter logic [31:0] BASE   = 32'h0250_0000,
    parameter int          BYTES  = 1 << 20,
    parameter int          RLAT   = 14,
    parameter int          WLAT   = 8,
    parameter int          JITTER = 0,
    parameter int          DEPTH  = 8
)  (input  wire           i_clk,
    input  wire           i_rst_n,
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
    input  wire           i_bready
);
    /* verilator lint_off MULTIDRIVEN */
    logic [7:0] mem [BYTES];
    /* verilator lint_on MULTIDRIVEN */
    initial for (int k = 0; k < BYTES; k++) mem[k] = '0;
    int n_reads = 0, n_writes = 0, n_beats = 0, n_bad = 0, n_proto = 0;
    // How long the bench waits for everything to be answered; the rest does nothing
    int rlat = 120, wlat = WLAT, jitter = JITTER, depth = DEPTH, n_rq = 0;
    int rq [$];
    wire w_unused = &{1'b0, RLAT[0]};

    // The rules and counts of the model it stands for
    function automatic bit f_in(input logic [31:0] a, input logic [3:0] l);
        return a >= BASE && (a - BASE) + 32'({l, 3'b000}) <= 32'(BYTES - 8);
    endfunction
    always @(posedge i_clk) begin
        if (i_arvalid && o_arready) begin
            n_reads++;
            if (!f_in(i_araddr, i_arlen)) n_bad++;
            if (i_arsize != 2'b11 || i_arburst != 2'b01 || i_araddr[2:0] != 3'd0 ||
                (13'(i_araddr[11:0]) + 13'({i_arlen, 3'b000})) > 13'd4095) n_proto++;
        end
        if (i_awvalid && o_awready) begin
            n_writes++;
            if (!f_in(i_awaddr, i_awlen)) n_bad++;
            if (i_awsize != 2'b11 || i_awburst != 2'b01 || i_awaddr[2:0] != 3'd0 ||
                (13'(i_awaddr[11:0]) + 13'({i_awlen, 3'b000})) > 13'd4095) n_proto++;
        end
        if (i_wvalid && o_wready) n_beats++;
    end

    wire          w_mclk, w_mwr, w_mrd;
    wire  [27:0]  w_madr;
    wire  [127:0] w_mwdat;
    wire  [15:0]  w_mmask;
    logic [127:0] r_mrdat;
    wire  [31:0]  w_at = 32'(w_madr) - 32'(BASE[27:0]);
    always @(posedge w_mclk) begin
        if (w_mwr) for (int i = 0; i < 16; i++)
            if (!w_mmask[i] && w_at + 32'(i) < 32'(BYTES)) mem[w_at + 32'(i)] <= w_mwdat[8*i +: 8];
        if (w_mrd) for (int i = 0; i < 16; i++)
            r_mrdat[8*i +: 8] <= (w_at + 32'(i) < 32'(BYTES)) ? mem[w_at + 32'(i)] : 8'hDE;
    end

    qk7_port_harness #(.HP(1)) u_port
    (   .i_aclk(i_clk), .i_rst_n(i_rst_n),
        .i_araddr(i_araddr), .i_arid(i_arid), .i_arlen(i_arlen),
        .i_arsize(i_arsize), .i_arburst(i_arburst), .i_arvalid(i_arvalid),
        .o_arready(o_arready), .o_rdata(o_rdata), .o_rid(o_rid),
        .o_rresp(o_rresp), .o_rlast(o_rlast), .o_rvalid(o_rvalid),
        .i_rready(i_rready), .i_awaddr(i_awaddr), .i_awid(i_awid),
        .i_awlen(i_awlen), .i_awsize(i_awsize), .i_awburst(i_awburst),
        .i_awvalid(i_awvalid), .o_awready(o_awready), .i_wdata(i_wdata),
        .i_wid(i_wid), .i_wstrb(i_wstrb), .i_wlast(i_wlast),
        .i_wvalid(i_wvalid), .o_wready(o_wready), .o_bid(o_bid),
        .o_bresp(o_bresp), .o_bvalid(o_bvalid), .i_bready(i_bready),
        .o_mclk(w_mclk), .o_mem_wr(w_mwr), .o_mem_rd(w_mrd), .o_mem_adr(w_madr),
        .o_mem_wdat(w_mwdat), .o_mem_mask(w_mmask), .i_mem_rdat(r_mrdat));
endmodule : ss_axi_hp_model
`default_nettype wire
