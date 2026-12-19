//---------------------------------------------------------------------------------------
// File Name: ps1_axi_mem_model.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: AXI3 slave memory for simulation (64 bits), with random latency
//      Stands in for the Zynq PS DDR behind S_AXI_HP0. WORDS 64-bit words from BASE;
//      an address outside them gets SLVERR. One read and one write at a time (the
//      master in ps1_ddr never issues more). Every handshake and response waits a random
//      0 to MAX_WAIT cycles (+SEED=n seeds it), so the master meets the latencies a real
//      DDR port gives. Bursts, read and write: INCR, 8-byte beats, each write beat
//      written as it is taken (its strobes), the response after the last; a write's
//      data is taken only once its address has been. The array mem is public: a bench
//      preloads it. BEAT_WAIT (if 0 or more) bounds the wait between the beats of a
//      burst on its own, as a DDR port streams a burst once it has started; at run time
//      +AXI_MAX_WAIT=n and +AXI_BEAT_WAIT=n replace the two bounds and +AXI_WORST makes
//      every wait its bound. +AXI_WR_DEPTH=n (1) takes up to n writes before the first
//      is answered, as the Zynq's port does: the responses come in order, each 0 to
//      MAX_WAIT cycles after the later of its last beat and the response before it, and a
//      write's data reach mem only with its response, so a read that overtakes it gets
//      the old data.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_axi_mem_model
#(
    parameter logic [31:0] BASE     = 32'h0100_0000,
    parameter int          WORDS    = 1 << 20,          // 8 MB
    parameter int          MAX_WAIT  = 12,
    parameter int          BEAT_WAIT = -1                // -1: MAX_WAIT
)
(
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire  [31:0] i_araddr,
    input  wire  [ 5:0] i_arid,
    input  wire  [ 3:0] i_arlen,
    input  wire  [ 1:0] i_arsize,
    input  wire  [ 1:0] i_arburst,
    input  wire         i_arvalid,
    output logic        o_arready,
    output logic [63:0] o_rdata,
    output logic [ 5:0] o_rid,
    output logic [ 1:0] o_rresp,
    output logic        o_rlast,
    output logic        o_rvalid,
    input  wire         i_rready,
    input  wire  [31:0] i_awaddr,
    input  wire  [ 5:0] i_awid,
    input  wire  [ 3:0] i_awlen,
    input  wire  [ 1:0] i_awsize,
    input  wire  [ 1:0] i_awburst,
    input  wire         i_awvalid,
    output logic        o_awready,
    input  wire  [63:0] i_wdata,
    input  wire  [ 5:0] i_wid,
    input  wire  [ 7:0] i_wstrb,
    input  wire         i_wlast,
    input  wire         i_wvalid,
    output logic        o_wready,
    output logic [ 5:0] o_bid,
    output logic [ 1:0] o_bresp,
    output logic        o_bvalid,
    input  wire         i_bready
);
    logic [63:0] mem [0:WORDS-1];
    initial for (int i = 0; i < WORDS; i++) mem[i] = 64'd0;

    // Its own sequence ($random updates seed): $urandom(seed) would reseed the
    // simulator's generator on every call, the same delay every time
    int seed = 1;
    int max_wait = MAX_WAIT, beat_wait = (BEAT_WAIT < 0) ? MAX_WAIT : BEAT_WAIT;
    bit worst = 1'b0;
    int wr_depth = 1;
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("AXI_MAX_WAIT=%d", max_wait));
        void'($value$plusargs("AXI_BEAT_WAIT=%d", beat_wait));
        worst = $test$plusargs("AXI_WORST");
        void'($value$plusargs("AXI_WR_DEPTH=%d", wr_depth));
    end
    function automatic int wait_cycles(input bit beat = 1'b0);
        int m;
        m = beat ? beat_wait : max_wait;
        return worst ? m : int'($unsigned($random(seed)) % (m + 1));
    endfunction

    function automatic logic in_range(input logic [31:0] a);
        return a >= BASE && (a - BASE) < WORDS * 8;
    endfunction

    // Read channel
    int          r_wait;
    logic        r_busy;
    logic [31:0] r_addr;
    logic [ 3:0] r_left;
    logic        r_bad;

    // Write channel
    int          w_wait;
    logic        w_have_a, w_have_d, w_resp;
    logic [31:0] w_addr;
    logic [ 3:0] w_left;                    // beats after the next
    logic        w_bad;

    // Writes taken ahead (wr_depth > 1)
    typedef struct { logic [31:0] a; logic [3:0] n; } aw_t;
    typedef struct { logic [31:0] a; logic [63:0] d; logic [7:0] s; bit last; } wb_t;
    aw_t         q_aw [$];                  // addresses whose beats are still to come
    wb_t         q_w  [$];                  // beats taken, not yet in mem
    int          q_n = 0, q_done = 0;       // writes taken and not answered; those with all beats
    int          q_wait = 0, q_beat = 0;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_arready <= 1'b0;  o_rvalid <= 1'b0;  o_rlast <= 1'b0;
            o_rdata   <= 64'd0; o_rid    <= 6'd0;  o_rresp <= 2'b00;
            r_busy    <= 1'b0;  r_wait   <= 0;     r_addr  <= 32'd0;
            r_left    <= 4'd0;  r_bad    <= 1'b0;
            o_awready <= 1'b0;  o_wready <= 1'b0;  o_bvalid <= 1'b0;
            o_bid     <= 6'd0;  o_bresp  <= 2'b00;
            w_have_a  <= 1'b0;  w_have_d <= 1'b0;  w_resp  <= 1'b0;
            w_wait    <= 0;     w_addr   <= 32'd0; w_bad   <= 1'b0;
            w_left    <= 4'd0;
        end else begin
            //-------------------------------------------------------------------------
            // Reads
            //-------------------------------------------------------------------------
            o_arready <= 1'b0;
            if (!r_busy) begin
                if (i_arvalid && !o_arready) begin
                    if (r_wait == 0) begin
                        o_arready <= 1'b1;
                        r_busy    <= 1'b1;
                        r_addr    <= i_araddr;
                        r_left    <= i_arlen;
                        o_rid     <= i_arid;
                        r_wait    <= wait_cycles();
                        if (i_arsize != 2'b11 || i_arburst != 2'b01 || i_araddr[2:0] != 3'd0)
                            $error("ps1_axi_mem_model: unsupported read %h size %0d burst %0d",
                                   i_araddr, i_arsize, i_arburst);
                    end else begin
                        r_wait <= r_wait - 1;
                    end
                end else if (!i_arvalid) begin
                    r_wait <= wait_cycles();
                end
            end else if (o_rvalid) begin
                if (i_rready) begin
                    o_rvalid <= 1'b0;
                    if (o_rlast) r_busy <= 1'b0;
                    r_wait <= wait_cycles(!o_rlast);
                end
            end else if (r_wait != 0) begin
                r_wait <= r_wait - 1;
            end else begin
                r_bad    = !in_range(r_addr);
                o_rdata  <= r_bad ? 64'hDEAD_BEEF_DEAD_BEEF : mem[(r_addr - BASE) >> 3];
                o_rresp  <= r_bad ? 2'b10 : 2'b00;
                o_rlast  <= (r_left == 4'd0);
                o_rvalid <= 1'b1;
                r_addr   <= r_addr + 32'd8;
                r_left   <= r_left - 4'd1;
            end

            //-------------------------------------------------------------------------
            // Writes: the address, then the beats (each one written as it is taken),
            // then the response
            //-------------------------------------------------------------------------
            o_awready <= 1'b0;
            o_wready  <= 1'b0;
            if (wr_depth > 1) begin
                if (i_awvalid && !o_awready && q_n < wr_depth) begin
                    o_awready <= 1'b1;
                    q_aw.push_back('{i_awaddr, i_awlen});
                    q_n++;
                    o_bid <= i_awid;
                    if (i_awsize != 2'b11 || i_awburst != 2'b01 || i_awaddr[2:0] != 3'd0 || !in_range(i_awaddr))
                        $error("ps1_axi_mem_model: unsupported write %h size %0d burst %0d",
                               i_awaddr, i_awsize, i_awburst);
                end
                // WREADY in a cycle takes the beat the master holds in it
                if (o_wready && i_wvalid) begin
                    q_w.push_back('{q_aw[0].a, i_wdata, i_wstrb, i_wlast});
                    if (i_wlast != (q_aw[0].n == 4'd0))
                        $error("ps1_axi_mem_model: WLAST %b with %0d beats left", i_wlast, q_aw[0].n);
                    q_aw[0].a += 32'd8;
                    q_aw[0].n -= 4'd1;
                    if (i_wlast) begin void'(q_aw.pop_front()); q_done++; end
                    q_beat = wait_cycles(1'b1);
                end else if (q_beat != 0) q_beat--;
                o_wready <= (q_aw.size() != 0) && (q_beat == 0);
                if (o_bvalid) begin
                    if (i_bready) begin
                        o_bvalid <= 1'b0;
                        q_n--;
                        q_wait = wait_cycles();
                    end
                end else if (q_done != 0) begin
                    if (q_wait != 0) q_wait--;
                    else begin
                        wb_t b;
                        do begin
                            b = q_w.pop_front();
                            for (int k = 0; k < 8; k++)
                                if (b.s[k]) mem[(b.a - BASE) >> 3][8*k +: 8] <= b.d[8*k +: 8];
                        end while (!b.last);
                        q_done--;
                        o_bresp  <= 2'b00;
                        o_bvalid <= 1'b1;
                    end
                end
            end else if (!w_resp) begin
                if (w_wait != 0) begin
                    w_wait <= w_wait - 1;
                end else begin
                    if (i_awvalid && !w_have_a && !o_awready) begin
                        o_awready <= 1'b1;
                        w_have_a  <= 1'b1;
                        w_addr    <= i_awaddr;
                        w_left    <= i_awlen;
                        w_bad     <= 1'b0;
                        o_bid     <= i_awid;
                        if (i_awsize != 2'b11 || i_awburst != 2'b01 || i_awaddr[2:0] != 3'd0)
                            $error("ps1_axi_mem_model: unsupported write %h size %0d burst %0d",
                                   i_awaddr, i_awsize, i_awburst);
                    end
                    if (i_wvalid && w_have_a && !w_have_d && !o_wready) begin
                        o_wready <= 1'b1;           // the master holds the beat until WREADY
                        if (!in_range(w_addr)) w_bad <= 1'b1;
                        else for (int b = 0; b < 8; b++)
                            if (i_wstrb[b]) mem[(w_addr - BASE) >> 3][8*b +: 8] <= i_wdata[8*b +: 8];
                        if (i_wlast != (w_left == 4'd0))
                            $error("ps1_axi_mem_model: WLAST %b with %0d beats left", i_wlast, w_left);
                        w_addr <= w_addr + 32'd8;
                        w_left <= w_left - 4'd1;
                        if (w_left == 4'd0) w_have_d <= 1'b1;
                    end
                    w_wait <= wait_cycles(w_have_a && !w_have_d && i_wvalid && !o_wready && w_left != 4'd0);
                end
                if (w_have_a && w_have_d && !o_awready && !o_wready) begin
                    o_bresp  <= w_bad ? 2'b10 : 2'b00;
                    o_bvalid <= 1'b1;
                    w_resp   <= 1'b1;
                end
            end else if (i_bready && o_bvalid) begin
                o_bvalid <= 1'b0;
                w_resp   <= 1'b0;
                w_have_a <= 1'b0;
                w_have_d <= 1'b0;
                w_wait   <= wait_cycles();
            end
        end
    end

    wire w_unused = &{1'b0, i_wid, r_bad, w_bad};

endmodule : ps1_axi_mem_model
`default_nettype wire
