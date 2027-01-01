//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_ddr_model.sv
//  Module:      greek_ddr_model
//  Description:
//      A DDR behind an AXI3 port, for simulation: BYTES at BASE. Up to eight reads are on their way,
//      as with the Zynq's S_AXI_HP0. A read's first beat comes LATENCY clocks after its address and up
//      to JITTER more, one in 64 reads REFRESH more. Reads with one ID keep their order; of the IDs
//      (0 to 3) one goes first whose time has come. Ready signals drop at random. o_errors counts what
//      isn't allowed: an address outside, one that isn't a multiple of 8, a valid that is taken back.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_ddr_model #(
    parameter logic [31:0] BASE    = 32'h1000_0000,
    parameter int          BYTES   = 1 << 26,
    parameter int          LATENCY = 25,
    parameter int          JITTER  = 8,
    parameter int          REFRESH = 40
) (
    input  wire          i_clk,
    input  wire  [31:0]  i_araddr,
    input  wire  [1:0]   i_arid,
    input  wire  [3:0]   i_arlen,
    input  wire          i_arvalid,
    output logic         o_arready,
    output logic [63:0]  o_rdata,
    output logic [1:0]   o_rid,
    output logic [1:0]   o_rresp,
    output logic         o_rlast,
    output logic         o_rvalid,
    input  wire          i_rready,
    input  wire  [31:0]  i_awaddr,
    input  wire          i_awvalid,
    output logic         o_awready,
    input  wire  [63:0]  i_wdata,
    input  wire  [7:0]   i_wstrb,
    input  wire          i_wvalid,
    output logic         o_wready,
    output logic [1:0]   o_bresp,
    output logic         o_bvalid,
    input  wire          i_bready,
    output int           o_errors,
    output int           o_reads,
    output int           o_writes
);
    typedef struct { int adr; int len; longint due; } read_t;
    logic [7:0]  mem [0:BYTES-1];
    read_t       q0 [$], q1 [$], q2 [$], q3 [$];
    read_t       now;
    bit          busy, aw, w;
    logic [1:0]  id;
    int          beat, waw;
    logic [63:0] wd;
    logic [7:0]  ws;
    longint      t;
    logic        ar_q = 0, aw_q = 0, w_q = 0;
    logic [31:0] ara_q;

    initial begin
        {o_arready, o_rvalid, o_rlast, o_rid, o_awready, o_wready, o_bvalid} = '0;
        o_rresp = 0; o_bresp = 0; o_rdata = '0; o_errors = 0; o_reads = 0; o_writes = 0;
    end

    function automatic bit bad(input logic [31:0] a, input int bytes);
        return a < BASE || a + bytes > BASE + BYTES || a[2:0] != 0;
    endfunction

    always @(posedge i_clk) begin : READS
        read_t r;
        t = t + 1;
        if (ar_q && (!i_arvalid || i_araddr != ara_q)) o_errors <= o_errors + 1;
        ar_q  <= i_arvalid && !o_arready;
        ara_q <= i_araddr;
        if (i_arvalid && o_arready) begin
            if (bad(i_araddr, 8 * (int'(i_arlen) + 1))) begin
                o_errors <= o_errors + 1;
                $display("greek_ddr_model: read of %08x", i_araddr);
            end
            r.adr = int'(i_araddr - BASE) & (BYTES - 1); r.len = int'(i_arlen);
            r.due = t + LATENCY + $urandom_range(JITTER) + ($urandom_range(63) == 0 ? REFRESH : 0);
            case (i_arid) 2'd0: q0.push_back(r); 2'd1: q1.push_back(r); 2'd2: q2.push_back(r); default: q3.push_back(r); endcase
            o_reads <= o_reads + 1;
        end
        o_arready <= (q0.size() + q1.size() + q2.size() + q3.size() + int'(busy) < 7) && ($urandom_range(7) != 0);
        if (!o_rvalid || i_rready) begin
            o_rvalid <= 1'b0;
            if (!busy) begin
                if      (q1.size() > 0 && q1[0].due <= t) begin now = q1.pop_front(); busy = 1; id = 1; beat = 0; end
                else if (q2.size() > 0 && q2[0].due <= t) begin now = q2.pop_front(); busy = 1; id = 2; beat = 0; end
                else if (q0.size() > 0 && q0[0].due <= t) begin now = q0.pop_front(); busy = 1; id = 0; beat = 0; end
                else if (q3.size() > 0 && q3[0].due <= t) begin now = q3.pop_front(); busy = 1; id = 3; beat = 0; end
            end
            if (busy) begin
                o_rvalid <= 1'b1;
                o_rid    <= id;
                o_rlast  <= beat == now.len;
                for (int i = 0; i < 8; i++) o_rdata[8*i +: 8] <= mem[now.adr + 8 * beat + i];
                if (beat == now.len) busy = 0;
                beat++;
            end
        end
    end : READS

    always @(posedge i_clk) begin : WRITES
        if ((aw_q && !i_awvalid) || (w_q && !i_wvalid)) o_errors <= o_errors + 1;
        aw_q <= i_awvalid && !o_awready;
        w_q  <= i_wvalid && !o_wready;
        if (i_awvalid && o_awready) begin
            aw = 1; waw = int'(i_awaddr - BASE) & (BYTES - 1);
            if (bad(i_awaddr, 8)) begin o_errors <= o_errors + 1; $display("greek_ddr_model: write to %08x", i_awaddr); end
        end
        if (i_wvalid && o_wready) begin w = 1; wd = i_wdata; ws = i_wstrb; end
        if (o_bvalid && i_bready) o_bvalid <= 1'b0;
        if (aw && w && $urandom_range(3) == 0) begin
            for (int i = 0; i < 8; i++) if (ws[i]) mem[waw + i] = wd[8*i +: 8];
            aw = 0; w = 0; o_bvalid <= 1'b1; o_writes <= o_writes + 1;
        end
        o_awready <= !aw && !(i_awvalid && o_awready) && ($urandom_range(3) != 0);
        o_wready  <= !w && !(i_wvalid && o_wready) && ($urandom_range(3) != 0);
    end : WRITES
endmodule : greek_ddr_model
`default_nettype wire
