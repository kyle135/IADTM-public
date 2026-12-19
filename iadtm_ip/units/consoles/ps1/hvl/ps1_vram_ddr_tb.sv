//---------------------------------------------------------------------------------------
// File Name: ps1_vram_ddr_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: ps1_vram_ddr's GPU port against a reference memory (make vram_ddr_smoke,
//      FEAT-091 step 2)
//      ps1_vram_ddr on ps1_axi_mem_model (random delays on every handshake), whose 1 MB
//      starts as random bytes: the clear after reset must make it 0. A driver acts as the
//      GPU does under its contract (a request stays until it is taken; the next one may
//      come the cycle after) with GPU-like streams: opaque spans, blended spans (each pixel
//      read, then written), texture rows (x 512-1023 of rows 0-63 and 256-319), a CLUT read
//      again and again, scattered pixels, a write and at once a read of the same pixel
//      (cached or not), rows y and y + 256 on the same cache line one after the other, and
//      gaps that let the write buffer send its idle lines. Every taken read's data must be
//      the reference's, in every later cycle without the wait until the next read's;
//      at the end, with the buffer sent, the DDR must equal the reference, pixel by pixel.
//      Before the streams the module is reset in the middle of an AXI transaction, once in
//      each state of each kind (clear, buffer line, fill, scan-out), for 1 to 20 clocks,
//      while the memory model, like the board's DDR port, is not: it must finish the
//      transaction, with no VALID dropped, then clear VRAM again.
//      +SEED=n, +N=streams.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_vram_ddr_tb;
    localparam logic [31:0] BASE = 32'h0180_0000;
`ifndef TB_CACHE_ROWS
    `define TB_CACHE_ROWS 256
`endif
`ifndef TB_WB_LINES
    `define TB_WB_LINES 4
`endif

    logic clk = 1'b0, rst_n = 1'b0, port_rst_n = 1'b0;
    logic       lreq = 1'b0;                // a scan-out span (the reset test's)
    logic [8:0] lreq_y = '0;
    always #15 clk = ~clk;

    // GPU port
    logic        we = 1'b0, re = 1'b0;
    logic        w4 = 1'b0;                 // a write of four pixels
    logic [ 1:0] pf = 2'd0;                 // a read's hint
    logic [18:0] addr = '0;
    logic [15:0] wdat = '0;
    wire  [15:0] rdat;
    wire         vwait, busy, err, hit, fill;

    // AXI
    wire [31:0] araddr, awaddr;
    wire [ 5:0] arid, rid, awid, wid, bid;
    wire [ 3:0] arlen, awlen;
    wire [ 1:0] arsize, arburst, rresp, awsize, awburst, bresp;
    wire        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    wire [63:0] rdata, wdata;
    wire [ 7:0] wstrb;
    wire        wlast, wvalid, wready, bvalid, bready;

    ps1_vram_ddr #( .BASE ( BASE ), .CACHE_ROWS ( `TB_CACHE_ROWS ), .WB_LINES ( `TB_WB_LINES ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_busy ( busy ), .o_err ( err ),
        .o_hit ( hit ), .o_fill ( fill ),
        .i_we ( we ), .i_w4 ( w4 ), .i_waddr ( addr ), .i_wdat ( wdat ), .i_re ( re ), .i_raddr ( addr ), .i_pf ( pf ),
        .o_rdat ( rdat ), .o_wait ( vwait ),
        .i_vclk ( clk ), .i_vrst_n ( rst_n ), .i_lreq_stb ( lreq ), .i_lreq_y ( lreq_y ),
        .i_lreq_x ( 10'd0 ), .i_lreq_n ( 11'd640 ), .i_vaddr ( 19'd0 ), .o_vdat ( ), .o_vdat2 ( ),
        .o_underrun ( ), .o_underruns ( ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arsize ( arsize ),
        .o_arburst ( arburst ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awid ( awid ), .o_awlen ( awlen ), .o_awsize ( awsize ),
        .o_awburst ( awburst ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wid ( wid ), .o_wstrb ( wstrb ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bid ( bid ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));

    ps1_axi_mem_model #( .BASE ( BASE ), .WORDS ( 1 << 17 ), .MAX_WAIT ( 12 ) ) u_mem (
        .i_clk ( clk ), .i_rst_n ( port_rst_n ),
        .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arsize ( arsize ),
        .i_arburst ( arburst ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ),
        .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( awid ), .i_awlen ( awlen ), .i_awsize ( awsize ),
        .i_awburst ( awburst ), .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( wid ), .i_wstrb ( wstrb ), .i_wlast ( wlast ),
        .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( bid ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ));

    //-----------------------------------------------------------------------------------
    // The stream: requests, each with idle cycles before it
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic        we;
        logic        w4;
        logic [ 1:0] pf;
        logic [18:0] a;
        logic [15:0] d;
        logic [ 7:0] gap;
    } op_t;
    op_t ops [$];
    int  n_kind [string];

    function automatic logic [18:0] yx(input int x, input int y);
        return {9'(y), 10'(x)};
    endfunction
    function automatic void op(input bit w, input logic [18:0] a, input int gap = 0);
        // hints as the GPU's, right or wrong: only the data count
        ops.push_back('{w, 1'b0, w ? 2'd0 : 2'($urandom_range(5) < 3 ? 0 : $urandom_range(3, 1)), a,
                        16'($urandom()), 8'(gap)});
    endfunction
    function automatic void op4(input logic [18:0] a);          // four pixels, a[1:0] = 0
        ops.push_back('{1'b1, 1'b1, 2'd0, a, 16'($urandom()), 8'd0});
    endfunction
    function automatic void count(input string k);
        if (n_kind.exists(k)) n_kind[k]++; else n_kind[k] = 1;
    endfunction
    // a frame-ish area most streams work in, so lines come back and hit
    function automatic int ry();
        return ($urandom_range(3) == 0) ? $urandom_range(511) : $urandom_range(239);
    endfunction

    function automatic void one_stream();
        int k, x, y, n;
        k = $urandom_range(99);
        x = $urandom_range(1023);
        y = ry();
        if (k < 20) begin                                       // opaque span
            n = $urandom_range(80, 1);
            if ($urandom_range(1) != 0) begin
                for (int i = 0; i < n; i++) op(1'b1, yx(x + i, y));
                count("opaque span");
            end else begin                                      // four at a time where it can
                for (int i = 0; i < n; )
                    if ((x + i) % 4 == 0 && n - i >= 4) begin op4(yx(x + i, y)); i += 4; end
                    else begin op(1'b1, yx(x + i, y)); i++; end
                count("opaque span, by four");
            end
        end else if (k < 35) begin                              // blended span
            n = $urandom_range(40, 1);
            for (int i = 0; i < n; i++) begin
                op(1'b0, yx(x + i, y));
                op(1'b1, yx(x + i, y));
            end
            count("blended span");
        end else if (k < 50) begin                              // texture row
            x = $urandom_range(1023, 512);
            y = (($urandom_range(1) != 0) ? 256 : 0) + $urandom_range(63);
            n = $urandom_range(64, 1);
            for (int i = 0; i < n; i++) op(1'b0, yx(x + i * $urandom_range(2), y));
            count("texture row");
        end else if (k < 55) begin                              // a CLUT, read again
            x = 16 * $urandom_range(63, 32);
            y = (($urandom_range(1) != 0) ? 256 : 0) + $urandom_range(63);
            for (int r = 0; r < 3; r++)
                for (int i = 0; i < 16; i++) op(1'b0, yx(x + i, y));
            count("CLUT");
        end else if (k < 70) begin                              // scattered pixels
            n = $urandom_range(20, 1);
            for (int i = 0; i < n; i++)
                op(1'($urandom_range(1)), yx($urandom_range(1023), ry()), $urandom_range(2));
            count("scattered");
        end else if (k < 80) begin                              // write, then read it
            op(1'b1, yx(x, y));
            op(1'b0, yx(x, y));
            if ($urandom_range(1) != 0) op(1'b0, yx(x ^ 1, y));      // its neighbour too
            count("write then read");
        end else if (k < 90) begin                              // y and y + 256
            y = $urandom_range(255);
            n = $urandom_range(6, 2);
            for (int i = 0; i < n; i++) begin
                op(1'($urandom_range(2) == 0), yx(x + $urandom_range(3), y + 256 * (i % 2)));
            end
            count("y and y + 256");
        end else if (k < 95) begin                              // a line, read and redrawn
            x = x & ~15;
            for (int i = 0; i < 16; i++) op(1'b0, yx(x + i, y));
            for (int i = 0; i < 16; i++) op(1'b1, yx(x + i, y));
            for (int i = 0; i < 16; i++) op(1'b0, yx(x + i, y));
            count("line read, written, read");
        end else begin                                          // idle
            op(1'b0, yx(x, y), $urandom_range(200, 40));
            count("idle gap");
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // The driver: the GPU's contract
    //-----------------------------------------------------------------------------------
    int  op_i = 0;
    int  gap_left = 0;
    bit  taken = 1'b0;                      // the request at the last edge was taken
    bit  running = 1'b0, drained = 1'b0;
    always @(negedge clk) begin
        if (running) begin
            if (we || re) begin
                if (taken) begin
                    we = 1'b0;  re = 1'b0;
                    op_i++;
                    if (op_i < ops.size()) gap_left = int'(ops[op_i].gap);
                end
            end
            if (!(we || re) && op_i < ops.size()) begin
                if (gap_left > 0) gap_left--;
                else begin
                    we = ops[op_i].we;  re = !ops[op_i].we;
                    addr = ops[op_i].a;  wdat = ops[op_i].d;
                    w4 = ops[op_i].w4;   pf = ops[op_i].pf;
                end
            end
            if (op_i >= ops.size()) drained = 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // The checker: at each edge, the request taken, and the read data
    //-----------------------------------------------------------------------------------
    logic [15:0] ref_mem [0:524287];
    initial foreach (ref_mem[i]) ref_mem[i] = 16'd0;
    logic [15:0] exp_dat;
    bit          exp_v = 1'b0;
    int          errors = 0;
    longint      n_rd = 0, n_wr = 0, n_hit = 0, n_fill = 0, n_wait = 0, n_rcheck = 0;
    longint      n_ahead = 0, n_queued = 0;
    longint      n_flush_for_fill = 0, n_conflict = 0;
    logic [18:0] last_rd = '0;

    task automatic fail(input string s);
        errors++;
        if (errors <= 10) $display("FAIL %s", s);
    endtask

    // AXI: a VALID once up stays up until its READY, through a reset too
    logic [2:0] p_held = '0;
    always @(posedge clk) begin
        if ((p_held & ~{arvalid, awvalid, wvalid}) != 3'd0) begin
            errors++;
            if (errors < 20) $display("FAIL: AR/AW/W valid %b dropped before ready at %0t",
                                      p_held & ~{arvalid, awvalid, wvalid}, $time);
        end
        p_held <= {arvalid && !arready, awvalid && !awready, wvalid && !wready} & {3{port_rst_n}};
    end

    always @(posedge clk) begin
        taken <= (we || re) && !vwait;
        if (rst_n && !busy) begin
            if (exp_v && !vwait) begin
                n_rcheck++;
                if (rdat !== exp_dat)
                    fail($sformatf("read (%0d, %0d): %h, reference %h", last_rd[9:0], last_rd[18:10],
                                   rdat, exp_dat));
            end
            if ((we || re) && !vwait) begin
                if (we) begin
                    for (int i = 0; i < (w4 ? 4 : 1); i++) ref_mem[addr + 19'(i)] = wdat;
                    n_wr++;
                end else begin
                    // y and y + 256 on one line, one after the other
                    if (exp_v && last_rd[18:4] != addr[18:4] && last_rd[17:4] == addr[17:4]) n_conflict++;
                    exp_dat = ref_mem[addr];
                    exp_v   = 1'b1;
                    last_rd = addr;
                    n_rd++;
                end
            end
            if (vwait) n_wait++;
            if (hit)  n_hit++;
            if (fill) n_fill++;
            if (dut.w_start_pf) n_ahead++;
            if (int'(dut.r_bn) > 1) n_queued++;
            if (dut.w_wb_start && dut.w_need_fill && dut.w_any_match) n_flush_for_fill++;
        end
    end

    //-----------------------------------------------------------------------------------
    // A reset in the middle of a transaction: {kind, state} as ps1_vram_ddr numbers them
    //-----------------------------------------------------------------------------------
    localparam logic [4:0] RST_AT [0:9] = '{{2'd0, 3'd3}, {2'd0, 3'd4}, {2'd0, 3'd5},
                                            {2'd1, 3'd3}, {2'd1, 3'd4}, {2'd1, 3'd5},
                                            {2'd2, 3'd1}, {2'd2, 3'd2}, {2'd3, 3'd1}, {2'd3, 3'd2}};
    // kinds 0 and 1 are the write engine's, 2 and 3 the read engine's; a buffer line's
    // response (kind 1, state 5) comes with the write engine free again
    function automatic bit in_state(input logic [4:0] at);
        if (at == {2'd1, 3'd5}) return (dut.r_bn != '0) && (int'(dut.r_wst) == 0);
        if (at[4])              return {2'(dut.r_kind), 3'(dut.r_st)} == at;
        return {2'(dut.r_wkind), 3'(dut.r_wst)} == at;
    endfunction
    task automatic wait_clear();
        int t = 0;
        do begin
            @(negedge clk); t++;
            if (t > 5_000_000) $fatal(1, "FAIL vram_ddr: busy for 5,000,000 clocks after reset");
        end while (busy);
    endtask
    task automatic reset_at(input logic [4:0] at);
        int t = 0, skip = $urandom_range(2);
        forever begin
            @(negedge clk);
            t++;
            if (t > 100000) $fatal(1, "FAIL vram_ddr: kind %0d state %0d not seen", at[4:3], at[2:0]);
            if (in_state(at) && skip-- == 0) break;
            lreq = 1'b0;
            if (at[4:3] == 2'd3) begin
                if (t % 1000 == 1) begin lreq = 1'b1; lreq_y = 9'($urandom()); end
            end else if (at[4:3] != 2'd0 && (!(we || re) || taken)) begin
                we   = (at[4:3] == 2'd1);  re = !we;
                addr = 19'($urandom());    wdat = 16'($urandom());
            end
        end
        rst_n = 1'b0;
        we = 1'b0;  re = 1'b0;  lreq = 1'b0;  exp_v = 1'b0;
        if (err) fail("o_err set before a reset");
        repeat ($urandom_range(20, 1)) @(negedge clk);
        rst_n = 1'b1;
        foreach (ref_mem[i]) ref_mem[i] = 16'd0;
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin
        int seed, n;
        longint t0;
        seed = 1;  n = 4000;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("N=%d", n));
        void'($urandom(seed));
        for (int i = 0; i < n; i++) one_stream();
        $display("vram_ddr: seed %0d, %0d streams, %0d requests, cache %0d rows, %0d buffer lines",
                 seed, n, ops.size(), `TB_CACHE_ROWS, `TB_WB_LINES);
        // the DDR starts as whatever was there
        #1;
        for (int i = 0; i < (1 << 17); i++) u_mem.mem[i] = {$urandom(), $urandom()};
        repeat (5) @(posedge clk);
        port_rst_n = 1'b1;
        rst_n = 1'b1;
        foreach (RST_AT[i]) begin
            if (RST_AT[i][4:3] != 2'd0) wait_clear();
            reset_at(RST_AT[i]);
        end
        $display("vram_ddr: %0d resets in the middle of a transaction", $size(RST_AT));
        n_rd = 0; n_wr = 0; n_hit = 0; n_fill = 0; n_wait = 0; n_rcheck = 0;
        @(posedge clk);
        t0 = $time;
        while (busy) @(posedge clk);
        $display("vram_ddr: cleared in %0d cycles", ($time - t0) / 30);
        // the clear must have zeroed the DDR
        begin
            int bad;
            bad = 0;
            for (int i = 0; i < (1 << 17); i++) if (u_mem.mem[i] != 64'd0) bad++;
            if (bad != 0) fail($sformatf("%0d DDR words not cleared", bad));
        end
        gap_left = int'(ops[0].gap);
        running = 1'b1;
        fork
            wait (drained);
            begin
                repeat (200 * ops.size() + 100_000) @(posedge clk);
                fail("timeout: the stream did not finish");
                $finish;
            end
        join_any
        disable fork;
        // let the buffer send everything
        do repeat (64) @(posedge clk); while (dut.r_wb_v != '0 || !dut.w_quiet);
        begin
            int bad;
            logic [15:0] d;
            bad = 0;
            for (int i = 0; i < 524288; i++) begin
                d = u_mem.mem[i >> 2][16 * (i % 4) +: 16];
                if (d !== ref_mem[i]) begin
                    bad++;
                    if (bad <= 5) fail($sformatf("DDR (%0d, %0d): %h, reference %h", i % 1024, i / 1024,
                                                 d, ref_mem[i]));
                end
            end
            if (bad > 5) fail($sformatf("DDR: %0d pixels differ", bad));
        end
        if (err) fail("o_err set");
        if (n_fill == 0)           fail("no line fills");
        if (n_flush_for_fill == 0) fail("no fill waited for the write buffer");
        if (n_ahead == 0)          fail("no line read ahead");
        if (n_conflict == 0)       fail("rows y and y + 256 never met");
        $display("vram_ddr: %0d reads (%0d checks of read data), %0d writes, %0d fills, %0d cycles of wait",
                 n_rd, n_rcheck, n_wr, n_fill, n_wait);
        $display("vram_ddr: %0d buffer lines sent first for a fill, %0d reads of y then y + 256",
                 n_flush_for_fill, n_conflict);
        $display("vram_ddr: %0d lines read ahead, %0d cycles with two or more buffer lines unanswered",
                 n_ahead, n_queued);
        foreach (n_kind[k]) $display("vram_ddr:   %-26s %0d", k, n_kind[k]);
        if (errors == 0) $display("PASS vram_ddr seed %0d", seed);
        else             $display("FAIL vram_ddr seed %0d: %0d errors", seed, errors);
        $finish;
    end
endmodule : ps1_vram_ddr_tb
`default_nettype wire
