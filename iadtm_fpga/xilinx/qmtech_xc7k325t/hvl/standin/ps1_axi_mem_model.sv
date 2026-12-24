//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_axi_mem_model.sv
//  Module:      ps1_axi_mem_model
//  Description:
//      The PS1's AXI memory model (iadtm_ip/units/consoles/ps1/hvl/ps1_axi_mem_model.sv)
//      with this board's memory port in it: same name, ports, parameters and mem, compiled
//      in its place, so the PS1's own benches run unchanged on the port. MAX_WAIT and
//      BEAT_WAIT, and the model's plusargs, do nothing here. HP1 for the VRAM's base.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_axi_mem_model
#(  parameter logic [31:0] BASE      = 32'h0100_0000,
    parameter int          WORDS     = 1 << 20,
    parameter int          MAX_WAIT  = 12,
    parameter int          BEAT_WAIT = -1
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
    logic [63:0] mem [0:WORDS-1];
    initial for (int i = 0; i < WORDS; i++) mem[i] = 64'd0;
    int          n_bad = 0;
    // A bench prints these; they do nothing here
    int          max_wait = MAX_WAIT, beat_wait = BEAT_WAIT, wr_depth = 1;
    bit          worst = 1'b0;

    wire          w_mclk, w_mwr, w_mrd;
    wire  [27:0]  w_madr;
    wire  [127:0] w_mwdat;
    wire  [15:0]  w_mmask;
    logic [127:0] r_mrdat;
    wire  [31:0]  w_word = (32'(w_madr) - 32'(BASE[27:0])) >> 3;     // Of the low half
    always @(posedge w_mclk) begin
        if ((w_mwr || w_mrd) && (32'(w_madr) < 32'(BASE[27:0]) || w_word + 1 >= WORDS)) begin
            n_bad++;
            if (n_bad < 10) $error("ps1_axi_mem_model: %h is outside the memory", w_madr);
        end
        else begin
            if (w_mwr) for (int i = 0; i < 8; i++) begin
                if (!w_mmask[i])     mem[w_word][8*i +: 8]     <= w_mwdat[8*i +: 8];
                if (!w_mmask[8 + i]) mem[w_word + 1][8*i +: 8] <= w_mwdat[64 + 8*i +: 8];
            end
            if (w_mrd) r_mrdat <= {mem[w_word + 1], mem[w_word]};
        end
    end

    qk7_port_harness #(.HP(BASE == 32'h0180_0000 ? 1 : 0)) u_port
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
endmodule : ps1_axi_mem_model
`default_nettype wire
