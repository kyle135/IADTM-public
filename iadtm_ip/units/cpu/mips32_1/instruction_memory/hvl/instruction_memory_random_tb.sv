//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     instruction_memory_random_tb
// Description:     Random test of the fetch unit against a model of the PC, an I-cache on
//                  the line port and a memory whose words change while it runs.
//                  Every cycle may stall, flush, redirect, defer, or store to a line. Checked:
//                    - each PC the unit moves past is delivered once, in order, and no
//                      other cycle delivers a word;
//                    - a word is never older than the last invalidation of its line;
//                    - an uncacheable fetch always gets the word memory holds now.
//                    - with UNCACHED_WORD at most one buffer holds an uncacheable word, so
//                      a delay loop of two such words reaches the bus on every pass.
//                  A store drops the line buffers when it hits o_line_base or
//                  o_line_base2, as the R3000A mode does in mips32_1.
//                  +SEED=n, +CYCLES=n.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module instruction_memory_random_tb #(
    parameter bit LINE_PORT     = 1'b1,
    parameter bit NEXT_LINE     = 1'b1,
    parameter bit UNCACHED_WORD = 1'b0,
    parameter bit FAST_ADD      = 1'b0
);
    localparam int LINES = 64;                  // 1 KB of code, looked up one line past its end

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        stall = 0, flush = 0, redirect = 0, defer = 0, inval_ev = 0, store_ev = 0;
    int          store_line = 0;
    logic [31:0] pc = 32'h0, target = 32'h0;
    logic [ 1:0] kind = 0, target_kind = 0;     // 0, 1 cacheable; 2 uncacheable; 3 once
    wire         cacheable = !kind[1];
    logic        hready = 1'b1;
    logic [31:0] hrdata;
    wire         hsel, hwrite, valid, hold, lreq, lcache;
    wire  [ 1:0] htrans;
    wire  [ 2:0] hsize;
    wire  [ 3:0] hprot;
    wire  [31:0] haddr, hwdata, instr, laddr, base, base2;
    logic        lhit;
    logic [127:0] ldata;

    wire store_hits = store_ev && ((base[31:4] == 28'(store_line)) || (base2[31:4] == 28'(store_line)));

    instruction_memory #(.LINE_PORT(LINE_PORT), .NEXT_LINE(NEXT_LINE), .UNCACHED_WORD(UNCACHED_WORD), .FAST_ADD(FAST_ADD)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .Stall(stall), .Flush(flush),
        .Invalidate(inval_ev || store_hits), .Redirect(redirect), .Defer(defer),
        .program_counter(pc), .program_counter_buffer(pc[4]), .program_counter_cacheable(cacheable), .program_counter_once(kind == 2'd3),
        .HSEL(hsel), .HWRITE(hwrite), .HTRANS(htrans), .HSIZE(hsize), .HPROT(hprot), .HADDR(haddr),
        .HWDATA(hwdata), .HRDATA(hrdata), .HREADY(hready), .HRESP(1'b0),
        .instructionValid(valid), .instruction(instr), .pc_hold(hold),
        .o_line_req(lreq), .o_line_addr(laddr), .o_line_cacheable(lcache),
        .i_line_hit(lhit), .i_line_data(ldata), .o_line_base(base), .o_line_base2(base2));

    // A word: 12 bits of version, then opcode bits that make some words look like branches
    int ver    [0:LINES];                       // memory's version of each line
    int minver [0:LINES];                       // the version at the line's last invalidation
    int cver   [0:LINES];                       // the I-cache's version
    logic cpres [0:LINES];
    function automatic logic [31:0] word(input logic [31:0] a, input int v);
        logic [31:0] h;
        h = (a >> 2) * 32'h9E37_79B1;
        return {3'b000, h[31:29], h[28:26] & 3'b001, 1'b0, a[11:2], 12'(v)};
    endfunction
    function automatic int ln(input logic [31:0] a); return int'(a[10:4]); endfunction

    // I-cache: answers in the cycle after the request; valid bits are read in the answer
    logic        lq = 0;
    logic [31:0] la = 0;
    int          lv = 0;
    always @(posedge clk) begin
        lq <= lreq && lcache;
        la <= laddr;
        lv <= cver[ln(laddr)];
    end
    assign lhit = lq && cpres[ln(la)];
    always_comb for (int w = 0; w < 4; w++) ldata[32*w +: 32] = word({la[31:4], 2'(w), 2'b00}, lv);

    // Bus: the word is read from memory in the cycle the data phase ends
    logic        dp = 0;
    logic [31:0] da = 0;
    assign hrdata = word(da, ver[ln(da)]);
    logic fill_ok = 0;

    // PC model and checks
    int errors = 0, delivered = 0, early = 0, cyc = 0, cycles = 200000, seed = 1, quiet = 0;
    logic        want = 0;                      // the last edge moved the PC past this word
    logic [31:0] want_pc = 0;
    logic [ 1:0] want_kind = 0;
    int          want_min = 0, want_cur = 0;
    logic        held = 0;
    logic [31:0] held_instr = 0;
    logic        held_valid = 0;

    task automatic fail(input string s);
        errors++;
        if (errors <= 10) $display("FAIL: cycle %0d %s: pc %08h kind %0d instr %08h", cyc, s, want_pc, want_kind, instr);
    endtask

    always @(posedge clk) if (rst_n) begin
        cyc++;
        // What this edge should deliver
        held       <= stall && !flush;
        held_instr <= instr;
        held_valid <= valid;
        want       <= !stall && !flush && !redirect && !hold;
        want_pc    <= pc;
        want_kind  <= kind;
        want_min   <= minver[ln(pc)];
        want_cur   <= ver[ln(pc)];
        if (flush || redirect) begin pc <= target; kind <= target_kind; end
        else if (!hold)        pc <= {22'd0, pc[9:0] + 10'd4};
        if (NEXT_LINE && LINE_PORT && dut.nl_keep_c && lhit) early++;
        quiet <= (valid || stall || flush || redirect) ? 0 : quiet + 1;
        if (quiet > 200) begin fail("no progress"); $finish; end

        // Bus and fills
        if (hready) begin
            if (dp && hsel) begin
                if (da[3:2] == 2'd3 && fill_ok) begin
                    cpres[ln(da)] <= 1'b1;
                    cver[ln(da)]  <= ver[ln(da)];
                end
            end
            dp <= htrans[1];
            da <= haddr;
            if (htrans == 2'b10) begin
                fill_ok <= hprot[3];
                if (hprot[3]) cpres[ln(haddr)] <= 1'b0;
            end
        end
        // Stores: to memory alone, or with the line's invalidation
        if (store_ev) begin
            ver[store_line] <= ver[store_line] + 1;
            if (inval_ev) begin
                minver[store_line] <= ver[store_line] + 1;
                cpres[store_line]  <= 1'b0;
            end
            fill_ok <= 1'b0;
        end
        if ($urandom_range(0, 99) < 2) cpres[$urandom_range(0, LINES)] <= 1'b0;
    end

    always @(negedge clk) if (rst_n) begin
        int v;
        v = int'(instr[11:0]);
        if (held) begin
            if (valid !== held_valid || (valid && instr !== held_instr)) fail("changed during a stall");
        end else if (valid !== want) fail(want ? "a word was skipped" : "an unexpected word");
        else if (valid) begin
            delivered++;
            if (instr !== word(want_pc, v)) fail("wrong word");
            else if (want_kind[1] ? (v != (want_cur & 4095)) : (v < want_min || v > want_cur)) fail("stale word");
        end
        if (UNCACHED_WORD && (&(dut.line_valid_r & dut.line_single_r))) fail("two uncacheable words held");
        // Next cycle's events
        stall       = ($urandom_range(0, 99) < 15);
        flush       = ($urandom_range(0, 99) < 2);
        redirect    = !flush && ($urandom_range(0, 99) < 8);
        defer       = ($urandom_range(0, 99) < 15);
        target      = {22'd0, 8'($urandom), 2'b00};
        if ($urandom_range(0, 1) == 0) target = {22'd0, pc[9:4] - 6'($urandom_range(0, 1)), 2'($urandom), 2'b00};
        target_kind = 2'($urandom);
        store_ev    = ($urandom_range(0, 99) < 4);
        store_line  = ($urandom_range(0, 1) == 0) ? $urandom_range(0, LINES - 1) : (int'(pc[9:4]) + $urandom_range(0, 1)) % LINES;
        inval_ev    = store_ev && ($urandom_range(0, 1) == 0);
        hready      = ($urandom_range(0, 99) < 70);
        if (cyc >= cycles) begin
            if (delivered < cycles / 20) fail("too few words delivered");
            if (NEXT_LINE && LINE_PORT && early < cycles / 400) fail("too few early lookups");
            $display("LINE_PORT=%0d NEXT_LINE=%0d UNCACHED_WORD=%0d seed %0d: %0d words, %0d lines looked up early",
                     LINE_PORT, NEXT_LINE, UNCACHED_WORD, seed, delivered, early);
            $display("%s: instruction_memory_random_tb", errors == 0 ? "PASS" : "FAIL");
            $finish;
        end
    end

    initial begin
        void'($value$plusargs("CYCLES=%d", cycles));
        void'($value$plusargs("SEED=%d", seed));
        void'($urandom(seed));
        for (int i = 0; i <= LINES; i++) begin ver[i] = 1; minver[i] = 1; cver[i] = 1; cpres[i] = 1'b0; end
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
    end
endmodule
`default_nettype wire
