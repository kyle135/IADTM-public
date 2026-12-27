//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_axi_traffic.sv
//  Module:      qk7_axi_traffic
//  Description:
//      For simulation: an AXI3 master of 64 bits that never stops asking, and checks every
//      byte it reads. Bursts of 1 to 16 beats from any beat, random IDs and strobes (none
//      and all included), up to DEPTH reads and writes on their way, addresses and data
//      in either order, RREADY and BREADY dropped at random (STALL percent). Half of them
//      go to one 1 KB corner, so rows, banks and words are met again soon.
//      It keeps AXI's rules for a master that wants a certain answer: it reads a 128-byte
//      block only when its writes there are answered, and writes one only when its reads
//      there are back. So a read must give the last value written: an answer that comes
//      before the write counts, or a read that passes an answered write, shows.
//      i_run low lets what is on its way finish (o_idle).
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module qk7_axi_traffic
#(  parameter logic [31:0] BASE  = 32'h0F00_0000,
    parameter int          BYTES = 1 << 16,
    parameter int          DEPTH = 6,
    parameter int          STALL = 20,
    parameter int          BUSY  = 100,         // Percent of clocks it may ask on
    parameter logic [5:0]  IDS   = '1           // ID bits it uses
)  (input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_run,
    output logic          o_idle,
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output wire  [1:0]    o_arsize,
    output wire  [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output wire  [1:0]    o_awsize,
    output wire  [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output wire  [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    localparam int BLKS = BYTES / 128;
    assign o_arsize = 2'b11;  assign o_arburst = 2'b01;  assign o_awsize = 2'b11;
    assign o_awburst = 2'b01; assign o_wid = '0;

    typedef struct { int first; int len; logic [5:0] id; } tx_t;
    typedef struct { logic [63:0] d; logic [7:0] s; bit last; } beat_t;
    logic [7:0] refm [BYTES];
    bit         known [BYTES];                  // Written at least once
    int         rd_busy [BLKS], wr_busy [BLKS]; // Bursts on their way, per block
    tx_t        ar_q [$], rd_q [$];             // Reads to ask for; asked for
    tx_t        aw_q [$], wr_q [$];
    beat_t      w_q [$];
    logic [63:0] ex_q [$];                      // Each read beat's value and known bytes
    logic [7:0]  ex_k [$];
    int         r_beat = 0, w_sent = 0, aw_sent = 0;
    int         errors = 0, n_rd = 0, n_wr = 0;
    longint     n_beats = 0;

    initial begin
        for (int i = 0; i < BYTES; i++) known[i] = 1'b0;
        for (int i = 0; i < BLKS; i++) begin rd_busy[i] = 0; wr_busy[i] = 0; end
    end

    task automatic fail(input string s);
        errors++;
        if (errors <= 10) $display("[FAIL] qk7_axi_traffic %m: %s at %0t", s, $time);
    endtask

    function automatic tx_t draw();
        draw.len   = $urandom_range(2) == 0 ? 0 : int'($urandom_range(15));
        draw.first = int'($urandom_range(1)) != 0 ? int'($urandom_range(127))
                                                  : int'($urandom_range(BYTES / 8 - 1));
        if (draw.first + draw.len >= BYTES / 8) draw.first = BYTES / 8 - 1 - draw.len;
        draw.id    = 6'($urandom()) & IDS;
    endfunction

    wire w_go = i_run && ($urandom_range(99) < BUSY);

    always @(posedge i_clk) begin : MASTER
        automatic tx_t t;
        automatic beat_t b;
        automatic bit free;
        if (!i_rst_n) begin
            o_arvalid <= 1'b0; o_awvalid <= 1'b0; o_wvalid <= 1'b0;
            o_rready <= 1'b0; o_bready <= 1'b0; o_idle <= 1'b1;
            o_araddr <= '0; o_arid <= '0; o_arlen <= '0; o_awaddr <= '0; o_awid <= '0;
            o_awlen <= '0; o_wdata <= '0; o_wstrb <= '0; o_wlast <= 1'b0;
        end
        else begin
            // Answers
            if (i_rvalid && o_rready) begin
                if (rd_q.size() == 0) fail("read data nobody asked for");
                else begin
                    for (int i = 0; i < 8; i++)
                        if (ex_k[0][i] && i_rdata[8*i +: 8] !== ex_q[0][8*i +: 8]) begin
                            fail($sformatf("read %h beat %0d gave %h, expected %h (bytes %b)",
                                 BASE + 32'(8 * rd_q[0].first), r_beat, i_rdata, ex_q[0], ex_k[0]));
                            break;
                        end
                    if (i_rid != rd_q[0].id) fail("RID");
                    if (i_rresp != 2'b00) fail("RRESP");
                    if (i_rlast != (r_beat == rd_q[0].len)) fail("RLAST");
                    void'(ex_q.pop_front()); void'(ex_k.pop_front());
                    n_beats++;
                    if (r_beat == rd_q[0].len) begin
                        for (int k = rd_q[0].first / 16; k <= (rd_q[0].first + rd_q[0].len) / 16; k++) rd_busy[k]--;
                        void'(rd_q.pop_front());
                        r_beat = 0;
                        n_rd++;
                    end
                    else r_beat++;
                end
            end
            if (i_bvalid && o_bready) begin
                if (wr_q.size() == 0) fail("an answer to no write");
                else begin
                    if (i_bid != wr_q[0].id) fail("BID");
                    if (i_bresp != 2'b00) fail("BRESP");
                    if (w_sent == 0 || aw_sent == 0) fail("an answer before its write was sent");
                    w_sent--; aw_sent--;
                    for (int k = wr_q[0].first / 16; k <= (wr_q[0].first + wr_q[0].len) / 16; k++) wr_busy[k]--;
                    n_beats += longint'(wr_q[0].len) + 1;
                    void'(wr_q.pop_front());
                    n_wr++;
                end
            end
            o_rready <= $urandom_range(99) >= STALL;
            o_bready <= $urandom_range(99) >= STALL;

            // New bursts
            if (w_go && rd_q.size() + ar_q.size() < DEPTH) begin
                t = draw();
                free = 1'b1;
                for (int k = t.first / 16; k <= (t.first + t.len) / 16; k++) if (wr_busy[k] != 0) free = 1'b0;
                if (free) begin
                    for (int k = t.first / 16; k <= (t.first + t.len) / 16; k++) rd_busy[k]++;
                    for (int n = 0; n <= t.len; n++) begin
                        automatic logic [63:0] d;
                        automatic logic [7:0]  kn;
                        for (int i = 0; i < 8; i++) begin
                            d[8*i +: 8] = refm[8 * (t.first + n) + i];
                            kn[i]       = known[8 * (t.first + n) + i];
                        end
                        ex_q.push_back(d); ex_k.push_back(kn);
                    end
                    ar_q.push_back(t);
                    rd_q.push_back(t);
                end
            end
            if (w_go && wr_q.size() < DEPTH) begin
                t = draw();
                free = 1'b1;
                for (int k = t.first / 16; k <= (t.first + t.len) / 16; k++) if (rd_busy[k] != 0) free = 1'b0;
                if (free) begin
                    for (int k = t.first / 16; k <= (t.first + t.len) / 16; k++) wr_busy[k]++;
                    for (int n = 0; n <= t.len; n++) begin
                        b.d    = {$urandom(), $urandom()};
                        b.s    = $urandom_range(1) == 0 ? 8'hFF : 8'($urandom());
                        b.last = (n == t.len);
                        for (int i = 0; i < 8; i++) if (b.s[i]) begin
                            refm[8 * (t.first + n) + i]  = b.d[8*i +: 8];
                            known[8 * (t.first + n) + i] = 1'b1;
                        end
                        w_q.push_back(b);
                    end
                    aw_q.push_back(t);
                    wr_q.push_back(t);
                end
            end

            // The three channels out, each in its own time
            if (o_arvalid && i_arready) o_arvalid <= 1'b0;
            if ((!o_arvalid || i_arready) && ar_q.size() > 0 && $urandom_range(3) != 0) begin
                t = ar_q.pop_front();
                o_arvalid <= 1'b1; o_araddr <= BASE + 32'(8 * t.first); o_arlen <= 4'(t.len); o_arid <= t.id;
            end
            if (o_awvalid && i_awready) begin o_awvalid <= 1'b0; aw_sent++; end
            if ((!o_awvalid || i_awready) && aw_q.size() > 0 && $urandom_range(3) != 0) begin
                t = aw_q.pop_front();
                o_awvalid <= 1'b1; o_awaddr <= BASE + 32'(8 * t.first); o_awlen <= 4'(t.len); o_awid <= t.id;
            end
            if (o_wvalid && i_wready) begin o_wvalid <= 1'b0; if (o_wlast) w_sent++; end
            if ((!o_wvalid || i_wready) && w_q.size() > 0 && $urandom_range(7) != 0) begin
                b = w_q.pop_front();
                o_wvalid <= 1'b1; o_wdata <= b.d; o_wstrb <= b.s; o_wlast <= b.last;
            end
            o_idle <= rd_q.size() == 0 && wr_q.size() == 0;
        end
    end : MASTER
endmodule : qk7_axi_traffic
`default_nettype wire
