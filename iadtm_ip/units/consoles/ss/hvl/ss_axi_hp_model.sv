//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_axi_hp_model.sv
//  Module:      ss_axi_hp_model
//  Description:
//      For simulation only (Saturn Gate 6 step 2, doc/SS_GATE6.md): an AXI3 slave of 64 bits
//      standing for the Zynq PS DDR behind S_AXI_HP1, with several transactions on their way
//      at once, as the port allows (ss_axi_ddr_model does one at a time).
//        RLAT    clocks from a read's address to its first beat; then a beat a clock
//        WLAT    clocks from a write's last beat to its answer
//        JITTER  0 to JITTER more on each, and channels not ready at random
//        +HP_RLAT=, +HP_WLAT=, +HP_JITTER= override them
//      Reads are answered in order, and writes too, but there is no order between the two, and
//      the model makes the worst of it: a write reaches the memory only with its answer, and a
//      read takes its data at random either when its address is taken or when it is answered.
//      So a master that reads what it has just written without waiting gets the old data, and
//      one that overwrites what it is still reading may get the new.
//      mem[] holds BYTES bytes from BASE. n_proto counts broken rules: beats of 8 bytes, INCR,
//      aligned, inside 4 KB, WLAST on the last beat.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_axi_hp_model
#(  parameter logic [31:0] BASE   = 32'h0250_0000,
    parameter int          BYTES  = 1 << 20,
    parameter int          RLAT   = 14,
    parameter int          WLAT   = 8,
    parameter int          JITTER = 0,
    parameter int          DEPTH  = 8           // reads, and writes, on their way
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,
    input  wire  [1:0]    i_arsize,
    input  wire  [1:0]    i_arburst,
    input  wire           i_arvalid,
    output logic          o_arready,
    output logic [63:0]   o_rdata,
    output logic [5:0]    o_rid,
    output logic [1:0]    o_rresp,
    output logic          o_rlast,
    output logic          o_rvalid,
    input  wire           i_rready,
    input  wire  [31:0]   i_awaddr,
    input  wire  [5:0]    i_awid,
    input  wire  [3:0]    i_awlen,
    input  wire  [1:0]    i_awsize,
    input  wire  [1:0]    i_awburst,
    input  wire           i_awvalid,
    output logic          o_awready,
    input  wire  [63:0]   i_wdata,
    input  wire  [5:0]    i_wid,
    input  wire  [7:0]    i_wstrb,
    input  wire           i_wlast,
    input  wire           i_wvalid,
    output logic          o_wready,
    output logic [5:0]    o_bid,
    output logic [1:0]    o_bresp,
    output logic          o_bvalid,
    input  wire           i_bready
);
    logic [7:0] mem [BYTES];
    int rlat = RLAT, wlat = WLAT, jitter = JITTER;
    int n_reads = 0, n_writes = 0, n_beats = 0, n_bad = 0, n_proto = 0;
    longint now = 0;

    initial begin
        void'($value$plusargs("HP_RLAT=%d", rlat));
        void'($value$plusargs("HP_WLAT=%d", wlat));
        void'($value$plusargs("HP_JITTER=%d", jitter));
        for (int k = 0; k < BYTES; k++) mem[k] = '0;
    end

    function automatic int f_more();
        return (jitter > 0) ? int'($urandom_range(0, jitter)) : 0;
    endfunction
    function automatic logic f_go();            // ready on this clock?
        return jitter == 0 || $urandom_range(0, 3) != 0;
    endfunction
    function automatic logic f_in(input logic [31:0] a);
        return a >= BASE && (a - BASE) <= 32'(BYTES - 8);
    endfunction
    function automatic logic [63:0] f_rd(input logic [31:0] a);
        f_rd = 64'hDEAD_BEEF_DEAD_BEEF;
        if (f_in(a)) for (int b = 0; b < 8; b++) f_rd[8*b +: 8] = mem[(a - BASE) + 32'(b)];
    endfunction
    task automatic rule(input string s);
        n_proto++;
        if (n_proto < 10) $display("FAIL ss_axi_hp_model: %s at %0t", s, $time);
    endtask
    function automatic logic f_4k(input logic [31:0] a, input logic [3:0] l);
        return (13'(a[11:0]) + 13'({l, 3'b000})) > 13'd4095;
    endfunction

    // Reads: one queue entry a beat
    typedef struct { logic [31:0] a; logic [63:0] d; logic early; logic last; logic [5:0] id; longint t; } rd_t;
    rd_t rq [$];
    int  n_rq = 0;                              // reads in rq
    // Writes: addresses, beats, and the answers due
    typedef struct { logic [31:0] a; logic [3:0] l; } aw_t;
    typedef struct { logic [63:0] d; logic [7:0] s; logic last; } w_t;
    aw_t    awq [$];
    w_t     wq [$];
    longint bq [$];                             // when each whole write is answered

    always @(posedge i_clk) begin
        now <= now + 1;
        if (!i_rst_n) begin
            o_arready <= 1'b0; o_rvalid <= 1'b0; o_rlast <= 1'b0; o_rdata <= '0; o_rid <= '0;
            o_rresp <= '0; o_awready <= 1'b0; o_wready <= 1'b0; o_bvalid <= 1'b0; o_bid <= '0;
            o_bresp <= '0;
            rq.delete(); awq.delete(); wq.delete(); bq.delete(); n_rq = 0;
        end else begin
            // read address
            if (i_arvalid && o_arready) begin
                longint t;
                t = now + rlat + f_more();
                if (i_arsize != 2'b11 || i_arburst != 2'b01 || i_araddr[2:0] != 3'd0)
                    rule("read size, burst or address");
                if (f_4k(i_araddr, i_arlen)) rule("read across 4 KB");
                n_reads++;
                n_rq++;
                for (int k = 0; k <= int'(i_arlen); k++) begin
                    rd_t e;
                    e.a     = i_araddr + 32'(8 * k);
                    e.early = ($urandom_range(0, 1) == 1);
                    e.d     = f_rd(e.a);
                    e.last  = (k == int'(i_arlen));
                    e.t     = t;
                    e.id    = i_arid;
                    if (!f_in(e.a)) n_bad++;
                    rq.push_back(e);
                end
            end
            // read data
            if (!o_rvalid || i_rready) begin
                o_rvalid <= 1'b0;
                if (rq.size() > 0 && now >= rq[0].t) begin
                    rd_t e;
                    e = rq.pop_front();
                    o_rvalid <= 1'b1;
                    o_rdata  <= e.early ? e.d : f_rd(e.a);
                    o_rlast  <= e.last;
                    o_rid    <= e.id;
                    o_rresp  <= f_in(e.a) ? 2'b00 : 2'b10;
                    if (e.last) n_rq--;
                end
            end
            o_arready <= (n_rq < DEPTH - 1) && f_go();

            // write address and data
            if (i_awvalid && o_awready) begin
                if (i_awsize != 2'b11 || i_awburst != 2'b01 || i_awaddr[2:0] != 3'd0)
                    rule("write size, burst or address");
                if (f_4k(i_awaddr, i_awlen)) rule("write across 4 KB");
                awq.push_back('{i_awaddr, i_awlen});
            end
            if (i_wvalid && o_wready) begin
                wq.push_back('{i_wdata, i_wstrb, i_wlast});
                n_beats++;
                if (i_wlast) bq.push_back(now + wlat + f_more());
            end
            // answers
            if (!o_bvalid || i_bready) begin
                o_bvalid <= 1'b0;
                if (bq.size() > 0 && awq.size() > 0 && now >= bq[0]) begin
                    aw_t a;
                    void'(bq.pop_front());
                    a = awq.pop_front();
                    for (int k = 0; k <= int'(a.l); k++) begin
                        w_t w;
                        logic [31:0] at;
                        w  = wq.pop_front();
                        at = a.a + 32'(8 * k);
                        if (w.last != (k == int'(a.l))) rule("WLAST");
                        if (!f_in(at)) n_bad++;
                        else for (int b = 0; b < 8; b++)
                            if (w.s[b]) mem[(at - BASE) + 32'(b)] = w.d[8*b +: 8];
                    end
                    n_writes++;
                    o_bvalid <= 1'b1;
                    o_bresp  <= f_in(a.a) ? 2'b00 : 2'b10;
                end
            end
            o_awready <= (awq.size() < DEPTH - 1) && f_go();
            o_wready  <= (wq.size() < 16 * DEPTH) && f_go();
        end
    end

    wire unused = &{1'b0, i_awid, i_wid};
endmodule
`default_nettype wire
