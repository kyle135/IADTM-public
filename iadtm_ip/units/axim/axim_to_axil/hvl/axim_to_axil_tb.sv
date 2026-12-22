//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        axim_to_axil_tb.sv
// Modules:     axim_to_axil_tb, axim_to_axil_check
// Description: axim_to_axil at D = 32 and 64. A random AXI4 master writes and reads at the
//              same time, in separate halves of a 4 KB AXI4-Lite memory with random delays.
//              Bytes are checked against a model kept from the AXI burst rules; the memory's
//              top eighth answers SLVERR. Monitors: VALID and payload hold until READY, one
//              AXI4-Lite transfer a beat, addresses aligned. +seed=n, +nops=n.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_to_axil_check #(parameter int D = 32) (output bit done, output int errors, output int checks);
    localparam int NB = D / 8, IDW = 5, MEM = 4096, BAD = MEM - MEM / 8;
    localparam logic [1:0] OKAY = 2'b00, SLVERR = 2'b10;

    bit clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic awvalid = 0, awready, wvalid = 0, wready, wlast = 0, bvalid, bready = 0;
    logic arvalid = 0, arready, rvalid, rready = 0, rlast;
    logic [IDW-1:0] awid = 0, bid, arid = 0, rid;
    logic [31:0] awaddr = 0, araddr = 0;
    logic [7:0] awlen = 0, arlen = 0;
    logic [2:0] awsize = 0, arsize = 0;
    logic [1:0] awburst = 0, arburst = 0, bresp, rresp;
    logic [D-1:0] wdata = 0, rdata;
    logic [NB-1:0] wstrb = 0;
    logic l_awvalid, l_awready = 0, l_wvalid, l_wready = 0, l_bvalid = 0, l_bready;
    logic l_arvalid, l_arready = 0, l_rvalid = 0, l_rready;
    logic [31:0] l_awaddr, l_araddr;
    logic [D-1:0] l_wdata, l_rdata = 0;
    logic [NB-1:0] l_wstrb;
    logic [1:0] l_bresp = 0, l_rresp = 0;

    axim_to_axil #(.IDW(IDW), .A(32), .D(D)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_s_axi_awvalid(awvalid), .o_s_axi_awready(awready), .i_s_axi_awid(awid), .i_s_axi_awaddr(awaddr),
        .i_s_axi_awlen(awlen), .i_s_axi_awsize(awsize), .i_s_axi_awburst(awburst),
        .i_s_axi_wvalid(wvalid), .o_s_axi_wready(wready), .i_s_axi_wdata(wdata), .i_s_axi_wstrb(wstrb), .i_s_axi_wlast(wlast),
        .o_s_axi_bvalid(bvalid), .i_s_axi_bready(bready), .o_s_axi_bid(bid), .o_s_axi_bresp(bresp),
        .i_s_axi_arvalid(arvalid), .o_s_axi_arready(arready), .i_s_axi_arid(arid), .i_s_axi_araddr(araddr),
        .i_s_axi_arlen(arlen), .i_s_axi_arsize(arsize), .i_s_axi_arburst(arburst),
        .o_s_axi_rvalid(rvalid), .i_s_axi_rready(rready), .o_s_axi_rid(rid), .o_s_axi_rdata(rdata),
        .o_s_axi_rresp(rresp), .o_s_axi_rlast(rlast),
        .o_m_axi_awvalid(l_awvalid), .i_m_axi_awready(l_awready), .o_m_axi_awaddr(l_awaddr),
        .o_m_axi_wvalid(l_wvalid), .i_m_axi_wready(l_wready), .o_m_axi_wdata(l_wdata), .o_m_axi_wstrb(l_wstrb),
        .i_m_axi_bvalid(l_bvalid), .o_m_axi_bready(l_bready), .i_m_axi_bresp(l_bresp),
        .o_m_axi_arvalid(l_arvalid), .i_m_axi_arready(l_arready), .o_m_axi_araddr(l_araddr),
        .i_m_axi_rvalid(l_rvalid), .o_m_axi_rready(l_rready), .i_m_axi_rdata(l_rdata), .i_m_axi_rresp(l_rresp)
    );

    task automatic check(input string lbl, input bit ok);
        checks++;
        if (!ok) begin
            errors++;
            if (errors < 20) $display("[%0t] FAIL D=%0d: %s", $time, D, lbl);
        end
    endtask

    // ---- AXI4-Lite memory: AW and W in either order, random delays ----
    logic [7:0]  mem [MEM], model [MEM];
    bit          aw_full = 0, w_full = 0, ar_full = 0;
    logic [31:0] aw_q, ar_q;
    logic [D-1:0] w_q;
    logic [NB-1:0] s_q;
    int          n_lite_wr = 0, n_lite_rd = 0;
    always @(posedge clk) begin
        automatic bit go = ($urandom_range(3) != 0);
        if (l_awvalid && l_awready) begin aw_full = 1; aw_q = l_awaddr; check("AWADDR aligned", l_awaddr % NB == 0); end
        if (l_wvalid  && l_wready)  begin w_full  = 1; w_q = l_wdata; s_q = l_wstrb; end
        if (l_arvalid && l_arready) begin ar_full = 1; ar_q = l_araddr; check("ARADDR aligned", l_araddr % NB == 0); end
        if (l_bvalid && l_bready) l_bvalid <= 0;
        if (l_rvalid && l_rready) l_rvalid <= 0;
        if (aw_full && w_full && !l_bvalid && go) begin
            n_lite_wr++;
            if (aw_q < BAD) for (int b = 0; b < NB; b++) if (s_q[b]) mem[aw_q + b] = w_q[8*b +: 8];
            l_bvalid <= 1;
            l_bresp  <= (aw_q < BAD) ? OKAY : SLVERR;
            aw_full = 0; w_full = 0;
        end
        if (ar_full && !l_rvalid && go) begin
            n_lite_rd++;
            for (int b = 0; b < NB; b++) l_rdata[8*b +: 8] <= (ar_q < BAD) ? mem[ar_q + b] : 8'h00;
            l_rvalid <= 1;
            l_rresp  <= (ar_q < BAD) ? OKAY : SLVERR;
            ar_full = 0;
        end
        l_awready <= !aw_full && ($urandom_range(2) != 0);
        l_wready  <= !w_full  && ($urandom_range(2) != 0);
        l_arready <= !ar_full && ($urandom_range(2) != 0);
    end

    // ---- VALID and payload hold until READY ----
    logic [127:0] held [7];
    bit   [6:0]   pend = 0;
    wire  [6:0]   v = {l_wvalid, l_awvalid, l_arvalid, rvalid, bvalid, 2'b00};
    wire  [6:0]   r = {l_wready, l_awready, l_arready, rready, bready, 2'b00};
    always @(posedge clk) if (rst_n) begin
        automatic logic [127:0] p [7];
        p[0] = 0; p[1] = 0;
        p[2] = 128'({bid, bresp});       p[3] = 128'({rid, rresp, rlast, rdata});
        p[4] = 128'(l_araddr);           p[5] = 128'(l_awaddr);          p[6] = 128'({l_wdata, l_wstrb});
        for (int i = 2; i < 7; i++) begin
            if (pend[i]) check("VALID and payload hold", v[i] && p[i] == held[i]);
            pend[i] = v[i] && !r[i];
            held[i] = p[i];
        end
    end

    // The master below drives 1 ns after the rising edge and samples on the falling one.
    // ---- Burst rules (AXI A3.4.1) ----
    function automatic int beat_address(input int start, input int n, input int len, input int size, input int burst);
        int bytes = 1 << size, total = bytes * (len + 1), a;
        if (burst == 0 || n == 0) return start;
        a = (start / bytes) * bytes + n * bytes;
        if (burst == 2 && a >= (start / total) * total + total) a -= total;
        return a;
    endfunction

    task automatic pick(input int base, output int a, output int len, output int size, output int burst);
        int total;
        size  = $urandom_range($clog2(NB));
        burst = $urandom_range(2);
        case (burst)
            2:       len = (2 << $urandom_range(3)) - 1;
            1:       len = ($urandom_range(15) == 0) ? 255 : $urandom_range(15);
            default: len = $urandom_range(15);
        endcase
        total = (len + 1) << size;
        a = base + int'($urandom_range(MEM / 2 - total));
        if (burst == 2 || $urandom_range(1) == 0) a = (a >> size) << size;
    endtask

    int nops = 1500, n_beats_wr = 0, n_beats_rd = 0;
    int n_burst [3], n_bad = 0, n_early = 0, n_late = 0;
    bit wr_done = 0, rd_done = 0, half = 0;

    task automatic cyc();
        @(posedge clk);
        #1;
    endtask

    task automatic write_burst(input int base);
        int a, len, size, burst, beats;
        bit bad = 0;
        logic [IDW-1:0] id = IDW'($urandom);
        pick(base, a, len, size, burst);
        beats = len + 1;
        case ($urandom_range(15))
            0: if (len > 0) begin beats = $urandom_range(len, 1); n_early++; end
            1: begin beats = len + 1 + $urandom_range(3, 1); n_late++; end
            default: ;
        endcase
        n_burst[burst]++;
        fork
            begin
                repeat ($urandom_range(4)) cyc();
                awvalid = 1; awid = id; awaddr = a; awlen = 8'(len); awsize = 3'(size); awburst = 2'(burst);
                do @(negedge clk); while (!awready);
                cyc();
                awvalid = 0;
            end
            for (int n = 0; n < beats; n++) begin
                automatic int            ba   = beat_address(a, n, len, size, burst);
                automatic int            word = ba - ba % NB;
                automatic logic [NB-1:0] s    = '0;
                automatic logic [D-1:0]  d    = D'({$urandom, $urandom});
                for (int b = ba; b < (ba >> size << size) + (1 << size); b++) s[b - word] = ($urandom_range(3) != 0);
                if (n <= len) begin
                    n_beats_wr++;
                    if (word >= BAD) bad = 1;
                    else for (int b = 0; b < NB; b++) if (s[b]) model[word + b] = d[8*b +: 8];
                end
                repeat ($urandom_range(5) / 4) cyc();
                wvalid = 1; wdata = d; wstrb = s; wlast = (n == beats - 1);
                do @(negedge clk); while (!wready);
                cyc();
                wvalid = 0;
            end
        join
        bready = 0;
        repeat ($urandom_range(2)) cyc();
        bready = 1;
        do @(negedge clk); while (!bvalid);
        if (bad) n_bad++;
        check("BID", bid == id);
        check("BRESP", bresp == ((bad || beats != len + 1) ? SLVERR : OKAY));
        cyc();
        bready = 0;
    endtask

    task automatic read_burst(input int base);
        int a, len, size, burst;
        logic [IDW-1:0] id = IDW'($urandom);
        pick(base, a, len, size, burst);
        n_burst[burst]++;
        arvalid = 1; arid = id; araddr = a; arlen = 8'(len); arsize = 3'(size); arburst = 2'(burst);
        do @(negedge clk); while (!arready);
        cyc();
        arvalid = 0;
        for (int n = 0; n <= len; n++) begin
            automatic int word = beat_address(a, n, len, size, burst);
            automatic bit same = 1;
            word -= word % NB;
            n_beats_rd++;
            rready = 0;
            repeat ($urandom_range(5) / 4) cyc();
            rready = 1;
            do @(negedge clk); while (!rvalid);
            for (int b = 0; b < NB; b++) if (word < BAD && rdata[8*b +: 8] !== model[word + b]) same = 0;
            check("RDATA", same);
            check("RID and RLAST", rid == id && rlast == (n == len));
            check("RRESP", rresp == ((word < BAD) ? OKAY : SLVERR));
            cyc();
            rready = 0;
        end
    endtask

    initial begin
        int seed;
        done = 0; errors = 0; checks = 0;
        if ($value$plusargs("seed=%d", seed)) void'($urandom(seed * 64 + D));
        void'($value$plusargs("nops=%d", nops));
        for (int i = 0; i < MEM; i++) begin mem[i] = 8'($urandom); model[i] = mem[i]; end
        repeat (4) @(posedge clk);
        rst_n <= 1;
        cyc();
        // Writer and reader swap halves between rounds, so everything written is read
        for (int k = 0; k < 10; k++) begin
            fork
                repeat (nops / 10) write_burst(half ? MEM / 2 : 0);
                repeat (nops / 10) read_burst(half ? 0 : MEM / 2);
            join
            half = !half;
        end
        begin
            automatic bit same = 1;
            for (int i = 0; i < BAD; i++) if (mem[i] !== model[i]) same = 0;
            check("memory at the end", same);
        end
        check("one AXI4-Lite write a beat", n_lite_wr == n_beats_wr);
        check("one AXI4-Lite read a beat",  n_lite_rd == n_beats_rd);
        check("every case was run", n_burst[0] > 0 && n_burst[1] > 0 && n_burst[2] > 0 && n_bad > 0 && n_early > 0 && n_late > 0);
        $display("D=%0d: %0d checks, %0d failed; beats written %0d, read %0d; FIXED/INCR/WRAP %0d/%0d/%0d; SLVERR writes %0d; WLAST early %0d, late %0d",
                 D, checks, errors, n_beats_wr, n_beats_rd, n_burst[0], n_burst[1], n_burst[2], n_bad, n_early, n_late);
        done = 1;
    end
endmodule : axim_to_axil_check

module axim_to_axil_tb;
    bit done32, done64;
    int err32, err64, chk32, chk64;
    axim_to_axil_check #(.D(32)) u_32 (.done(done32), .errors(err32), .checks(chk32));
    axim_to_axil_check #(.D(64)) u_64 (.done(done64), .errors(err64), .checks(chk64));
    initial begin
        fork
            wait (done32 && done64);
            #50ms;
        join_any
        if (!(done32 && done64)) $fatal(1, "[axim_to_axil_tb] TIMEOUT");
        if (err32 + err64 != 0)  $fatal(1, "[axim_to_axil_tb] FAIL: %0d", err32 + err64);
        $display("[axim_to_axil_tb] PASS");
        $finish;
    end
endmodule : axim_to_axil_tb
`default_nettype wire
