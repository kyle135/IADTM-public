//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_axi3_ddr_model.sv
//  Module:      tg16_axi3_ddr_model
//  Description:
//      The TurboDuo's DDR model (zedboard_xc7z020/tg16/hvl/tg16_axi3_ddr_model.sv) with
//      this board's memory port in it: same name, ports, parameters and mem, compiled in
//      its place, so the TurboDuo's own benches run unchanged on the port. RD_MIN and
//      RD_MAX do nothing. i_dead holds the READYs low, as there.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module tg16_axi3_ddr_model #(
    parameter int          MEM_BYTES = 4194304,
    parameter logic [31:0] BASE      = 32'h1000_0000,
    parameter int          RD_MIN    = 6,
    parameter int          RD_MAX    = 24
) (
    input  wire          i_clk,
    input  wire          i_dead,
    input  wire  [31:0]  i_araddr,
    input  wire  [3:0]   i_arlen,
    input  wire          i_arvalid,
    output wire          o_arready,
    output wire  [63:0]  o_rdata,
    output wire  [1:0]   o_rresp,
    output wire          o_rlast,
    output wire          o_rvalid,
    input  wire          i_rready,
    input  wire  [31:0]  i_awaddr,
    input  wire  [3:0]   i_awlen,
    input  wire          i_awvalid,
    output wire          o_awready,
    input  wire  [63:0]  i_wdata,
    input  wire  [7:0]   i_wstrb,
    input  wire          i_wlast,
    input  wire          i_wvalid,
    output wire          o_wready,
    output wire  [1:0]   o_bresp,
    output wire          o_bvalid,
    input  wire          i_bready,
    output int           o_errors,
    output int           o_reads,
    output int           o_writes
);
    logic [7:0] mem [0:MEM_BYTES-1];
    initial begin
        string f;
        int fd, n;
        for (int i = 0; i < MEM_BYTES; i++) mem[i] = 8'($urandom);
        if ($value$plusargs("DDR_LOAD=%s", f)) begin
            fd = $fopen(f, "rb");
            if (fd == 0) $fatal(1, "tg16_axi3_ddr_model: cannot open %s", f);
            n = $fread(mem, fd);
            $fclose(fd);
            $display("tg16_axi3_ddr_model: %0d bytes of %s at %08x", n, f, BASE);
        end
    end

    // No reset port: the board's port comes up a little after power-on
    logic [3:0] r_por = '0;
    always @(posedge i_clk) if (!(&r_por)) r_por <= r_por + 4'd1;

    function automatic bit f_out(input logic [31:0] a, input logic [3:0] l);
        return a < BASE || a + 8 * (32'(l) + 1) > BASE + MEM_BYTES || a[2:0] != 0;
    endfunction
    initial begin o_errors = 0; o_reads = 0; o_writes = 0; end
    always @(posedge i_clk) begin
        if (i_arvalid && o_arready) begin
            o_reads <= o_reads + 1;
            if (f_out(i_araddr, i_arlen)) begin o_errors <= o_errors + 1; $display("bad read address %08x", i_araddr); end
        end
        if (i_awvalid && o_awready && f_out(i_awaddr, i_awlen)) begin
            o_errors <= o_errors + 1; $display("bad write address %08x", i_awaddr);
        end
        if (o_bvalid && i_bready) o_writes <= o_writes + 1;
    end

    wire          w_mclk, w_mwr, w_mrd;
    wire  [27:0]  w_madr;
    wire  [127:0] w_mwdat;
    wire  [15:0]  w_mmask;
    logic [127:0] r_mrdat;
    wire  [31:0]  w_at = 32'(w_madr) - 32'(BASE[27:0]);     // 1000_0000h wraps to 0
    always @(posedge w_mclk) begin
        if (w_mwr) for (int i = 0; i < 16; i++)
            if (!w_mmask[i] && w_at + 32'(i) < 32'(MEM_BYTES)) mem[w_at + 32'(i)] <= w_mwdat[8*i +: 8];
        if (w_mrd) for (int i = 0; i < 16; i++)
            r_mrdat[8*i +: 8] <= (w_at + 32'(i) < 32'(MEM_BYTES)) ? mem[w_at + 32'(i)] : 8'hDE;
    end

    wire w_arready, w_awready, w_wready;
    assign o_arready = w_arready & ~i_dead;
    assign o_awready = w_awready & ~i_dead;
    assign o_wready  = w_wready  & ~i_dead;
    qk7_port_harness #(.HP(0)) u_port
    (   .i_aclk(i_clk), .i_rst_n(&r_por),
        .i_araddr(i_araddr), .i_arid(6'd0), .i_arlen(i_arlen), .i_arsize(2'b11),
        .i_arburst(2'b01), .i_arvalid(i_arvalid & ~i_dead), .o_arready(w_arready),
        .o_rdata(o_rdata), .o_rid(), .o_rresp(o_rresp), .o_rlast(o_rlast),
        .o_rvalid(o_rvalid), .i_rready(i_rready),
        .i_awaddr(i_awaddr), .i_awid(6'd0), .i_awlen(i_awlen), .i_awsize(2'b11),
        .i_awburst(2'b01), .i_awvalid(i_awvalid & ~i_dead), .o_awready(w_awready),
        .i_wdata(i_wdata), .i_wid(6'd0), .i_wstrb(i_wstrb), .i_wlast(i_wlast),
        .i_wvalid(i_wvalid & ~i_dead), .o_wready(w_wready),
        .o_bid(), .o_bresp(o_bresp), .o_bvalid(o_bvalid), .i_bready(i_bready),
        .o_mclk(w_mclk), .o_mem_wr(w_mwr), .o_mem_rd(w_mrd), .o_mem_adr(w_madr),
        .o_mem_wdat(w_mwdat), .o_mem_mask(w_mmask), .i_mem_rdat(r_mrdat));
endmodule
`default_nettype wire
