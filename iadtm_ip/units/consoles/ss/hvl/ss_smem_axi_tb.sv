//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_smem_axi_tb.sv
//  Module:      ss_smem_axi_tb
//  Description:
//      The sound RAM cache (ss_smem_axi) against a memory that orders nothing: a read takes
//      its data as its address is taken, and a write reaches the memory only as its
//      response is given, up to 40 clocks later. AXI allows both, so a read miss that does not
//      wait for the write before it reads the old line. (ss_axi_ddr_model answers in order,
//      so the whole-console benches cannot see that.)
//        * Random reads and writes, byte strobes included, in a few sets and tags so that lines
//          are evicted all the time; each read against a reference. Then every word again.
//        * Requests dropped before their answer (the 68000 put in reset).
//        * Resets between requests, each with the memory changed behind the cache's back: what
//          it held before a reset must not answer after it.
//        * An error response and a memory that stops answering: o_err, and no hang.
//      Also: a request's signals and an AXI handshake's hold until taken, and at the end the
//      memory holds what the reference does.
//        +RUNS=n (accesses in all, 200000)  +SEED=n
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_smem_axi_tb;
    localparam logic [31:0] BASE = 32'h0240_0000;
    localparam int TIMEOUT = 600;

    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic        req = 0, we = 0, ready, err;
    logic [18:0] adr = 0;
    logic [1:0]  be = 0;
    logic [15:0] wdat = 0, rdat;
    wire  [31:0] araddr, awaddr;
    wire  [3:0]  arlen;
    wire         arvalid, awvalid, wvalid, rready, bready;
    wire  [63:0] wdata;
    wire  [7:0]  wstrb;
    logic        arready = 0, awready = 0, wready = 0, rvalid = 0, rlast = 0, bvalid = 0;
    logic [63:0] rdata = 0;
    logic [1:0]  rresp = 0, bresp = 0;

    ss_smem_axi #(.BASE(BASE), .TIMEOUT(TIMEOUT)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(err),
        .i_req(req), .i_adr(adr), .i_we(we), .i_be(be), .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat),
        .o_araddr(araddr), .o_arid(), .o_arlen(arlen), .o_arsize(), .o_arburst(), .o_arvalid(arvalid),
        .i_arready(arready), .i_rdata(rdata), .i_rid(6'd0), .i_rresp(rresp), .i_rlast(rlast),
        .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awid(), .o_awlen(), .o_awsize(), .o_awburst(), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(), .o_wstrb(wstrb), .o_wlast(), .o_wvalid(wvalid),
        .i_wready(wready), .i_bid(6'd0), .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    int fails = 0, checks = 0, seed = 1, runs = 200000;
    int n_ar = 0, n_drop = 0, n_rst = 0, n_early = 0;
    function automatic void check(input bit ok, input string what);
        checks++;
        if (!ok) begin fails++; if (fails <= 10) $display("[FAIL] %0t %s", $time, what); end
    endfunction

    // The memory (bytes at their DDR addresses less BASE) and what it should hold
    logic [7:0] mem [1 << 19];
    logic [7:0] ref_m [1 << 19];

    //-----------------------------------------------------------------------------------
    // The memory's side. Inputs to the DUT change after the clock edge
    //-----------------------------------------------------------------------------------
    bit dead = 0, bad_r = 0, bad_b = 0;         // no answers; the next response is an error
    logic [63:0] rq [$];                        // beats to give, taken at the address
    int r_wait = 0, b_wait = 0;
    bit have_aw = 0, have_w = 0;
    logic [18:0] aw_a;
    logic [63:0] w_d;
    logic [7:0]  w_s;
    logic        p_arv = 0, p_awv = 0, p_wv = 0;
    logic [31:0] p_ara, p_awa;
    logic [63:0] p_wd;
    always @(posedge clk) if (!rst_n) begin
        rq.delete(); have_aw = 0; have_w = 0; p_arv = 0; p_awv = 0; p_wv = 0;
        arready <= #1 0; awready <= #1 0; wready <= #1 0; rvalid <= #1 0; bvalid <= #1 0;
    end else begin
        // held until taken (a timeout drops them: not looked at while dead)
        if (!dead) begin
            if (p_arv) check(arvalid && araddr == p_ara, "AR held");
            if (p_awv) check(awvalid && awaddr == p_awa, "AW held");
            if (p_wv)  check(wvalid && wdata == p_wd, "W held");
        end
        p_arv = arvalid && !arready; p_ara = araddr;
        p_awv = awvalid && !awready; p_awa = awaddr;
        p_wv  = wvalid && !wready;   p_wd  = wdata;
        // reads: the data as it is now
        if (rvalid && rready) begin
            void'(rq.pop_front());
            rvalid <= #1 0;
        end
        if (arvalid && arready) begin
            n_ar++;
            if (have_aw || have_w) n_early++;
            check(arlen == 3 && araddr[4:0] == 0 && araddr[31:19] == BASE[31:19], "AR: a whole line");
            for (int b = 0; b < 4; b++) begin
                logic [63:0] d;
                for (int k = 0; k < 8; k++) d[8*k +: 8] = mem[araddr[18:0] + 19'(8 * b + k)];
                rq.push_back(d);
            end
            r_wait = $urandom_range(0, 20);
        end
        if (r_wait > 0) r_wait--;
        else if (rq.size() > 0 && !(rvalid && !rready) && !dead && $urandom_range(0, 3) != 0) begin
            rvalid <= #1 1; rdata <= #1 bad_r ? ~rq[0] : rq[0]; rlast <= #1 rq.size() == 1;
            rresp <= #1 bad_r ? 2'b10 : 2'b00;
            if (bad_r && rq.size() == 1) bad_r = 0;
        end
        arready <= #1 !dead && rq.size() == 0 && $urandom_range(0, 2) != 0;
        // writes: into the memory only with the response
        if (bvalid && bready) bvalid <= #1 0;
        if (awvalid && awready) begin have_aw = 1; aw_a = awaddr[18:0]; b_wait = $urandom_range(0, 40); end
        if (wvalid && wready)   begin have_w = 1; w_d = wdata; w_s = wstrb; end
        if (have_aw && have_w) begin
            if (b_wait > 0) b_wait--;
            else if (!dead) begin
                for (int k = 0; k < 8; k++) if (w_s[k]) mem[{aw_a[18:3], 3'(k)}] = w_d[8*k +: 8];
                bvalid <= #1 1; bresp <= #1 bad_b ? 2'b10 : 2'b00; bad_b = 0;
                have_aw = 0; have_w = 0;
            end
        end
        awready <= #1 !dead && !have_aw && !(awvalid && awready) && $urandom_range(0, 2) != 0;
        wready  <= #1 !dead && !have_w  && !(wvalid && wready)   && $urandom_range(0, 2) != 0;
    end

    //-----------------------------------------------------------------------------------
    // The requester's side
    //-----------------------------------------------------------------------------------
    // Few sets, many tags, now and then anywhere; runs of neighbouring words
    logic [18:0] last_a = 0;
    function automatic logic [18:0] pick();
        case ($urandom_range(0, 7))
            0:       return 19'($urandom) & ~19'd1;
            1, 2, 3: return last_a + 19'd2;
            default: return {5'($urandom), 2'b00, 5'd0, 2'($urandom), 4'($urandom), 1'b0};
        endcase
    endfunction

    task automatic access(input logic [18:0] a, input bit w, input logic [1:0] b,
                          input logic [15:0] d, output logic [15:0] q);
        int t = 0;
        @(posedge clk); #1;
        req = 1; adr = a; we = w; be = b; wdat = d;
        forever begin
            @(negedge clk);
            if (ready) break;
            if (++t > 4 * TIMEOUT) begin check(0, "no answer"); break; end
        end
        q = rdat;
        @(posedge clk); #1; req = 0;
        last_a = a;
    endtask

    task automatic rd_check(input logic [18:0] a, input string what);
        logic [15:0] q;
        access(a, 0, 2'b11, 16'hDEAD, q);
        check(q === {ref_m[a], ref_m[a + 19'd1]}, $sformatf("%s: %05h read %04h, expected %02h%02h",
              what, a, q, ref_m[a], ref_m[a + 19'd1]));
    endtask

    task automatic wr(input logic [18:0] a, input logic [1:0] b, input logic [15:0] d);
        logic [15:0] q;
        access(a, 1, b, d, q);
        if (b[1]) ref_m[a] = d[15:8];
        if (b[0]) ref_m[a + 19'd1] = d[7:0];
    endtask

    task automatic drain();                     // nothing left in flight
        repeat (120) @(posedge clk);
    endtask

    task automatic reset(input bit change);
        drain();
        #1 rst_n = 0; n_rst++;
        repeat (3) @(posedge clk);
        if (change)
            for (int i = 0; i < 1 << 19; i++) begin mem[i] = 8'($urandom); ref_m[i] = mem[i]; end
        #1 rst_n = 1;
    endtask

    initial begin
        logic [15:0] q;
        void'($value$plusargs("RUNS=%d", runs)); void'($value$plusargs("SEED=%d", seed));
        void'($urandom(seed));
        for (int i = 0; i < 1 << 19; i++) begin mem[i] = 8'($urandom); ref_m[i] = mem[i]; end
        repeat (4) @(posedge clk); #1 rst_n = 1;

        for (int n = 0; n < runs; n++) begin
            logic [18:0] a;
            a = pick();
            case ($urandom_range(0, 9))
                0, 1, 2: wr(a, 2'($urandom_range(1, 3)), 16'($urandom));
                3: begin                        // a write, then at once a read of its line
                    wr(a, 2'b11, 16'($urandom));
                    rd_check(a ^ 19'({4'($urandom), 1'b0}), "after a write");
                end
                4: if ($urandom_range(0, 3) == 0) begin     // a read dropped before its answer
                    @(posedge clk); #1 req = 1; we = 0; be = 2'b11; adr = a;
                    repeat ($urandom_range(1, 12)) begin @(negedge clk); if (ready) break; end
                    @(posedge clk); #1 req = 0; n_drop++;
                    repeat ($urandom_range(1, 3)) @(posedge clk);
                end
                default: rd_check(a, "read");
            endcase
            if (n % (runs / 20) == runs / 20 - 1) reset(1);
        end
        for (int i = 0; i < 4096; i++) rd_check(19'(i * 2), "sweep");
        for (int i = 0; i < 4096; i++) wr(19'(i * 2), 2'b11, 16'($urandom));
        drain();
        begin
            int bad = 0;
            for (int i = 0; i < 1 << 19; i++) if (mem[i] !== ref_m[i]) bad++;
            check(bad == 0, $sformatf("the memory at the end: %0d bytes wrong", bad));
        end
        check(!err, "no error so far");

        // An error response to a read, then to a write
        reset(1); bad_r = 1; access(19'h12340, 0, 2'b11, 0, q); drain();
        check(err, "a read's error response raises o_err");
        rd_check(19'h12340, "the line of a failed read is fetched again");
        reset(1); bad_b = 1; access(19'h12340, 1, 2'b11, 16'h55AA, q); drain();
        check(err, "a write's error response raises o_err");
        // Nothing answers
        reset(1); dead = 1; access(19'h00100, 0, 2'b11, 0, q);
        check(q == 0 && err, "a dead memory: the read answers 0, o_err");
        repeat (2 * TIMEOUT) @(posedge clk); dead = 0;
        reset(1); check(!err, "a reset clears o_err"); rd_check(19'h00100, "after the memory is back");

        $display("%0d accesses, %0d line fills, %0d dropped, %0d resets, %0d fills beside a write",
                 runs, n_ar, n_drop, n_rst, n_early);
        if (fails == 0) $display("PASS: ss_smem_axi_tb, %0d checks", checks);
        else            $display("FAIL: ss_smem_axi_tb, %0d of %0d checks", fails, checks);
        $finish;
    end
endmodule
`default_nettype wire
