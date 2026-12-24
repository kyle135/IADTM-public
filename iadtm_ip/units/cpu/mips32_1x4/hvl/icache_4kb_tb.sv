//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        icache_4kb_tb.sv
//  Module:      icache_4kb_tb
//  Description:
//      Self-checking bench for icache_4kb. A master issues line fetches the way
//      instruction_memory does (four word beats, address and data phase in separate
//      cycles) and a downstream AHB slave with configurable wait states logs every
//      access that reaches the bus. A reference model of the direct-mapped cache predicts
//      hit or miss, the words returned (including stale words after the memory changes)
//      and the number of downstream beats for every fetch.
//        T1  first fetch after reset misses and fills (valid bits clear in one cycle)
//        T2  miss then hit on one line, hit timing, no downstream request on a hit
//        T3  conflict: two lines on one index evict each other
//        T4  addresses outside the cacheable window are never cached
//        T4b HPROT[3]=0 (uncached, e.g. kseg1) is forwarded and never fills, even on a
//            line that is valid in the cache
//        T5  hit serves old words after the memory changes; invalidate removes them
//        T6  fetch right after an invalidate misses and fills
//        T7  invalidate in the middle of a fill leaves the line invalid
//        T7b invalidate early in a long fill
//        T7c bursts cut short never leave a valid line
//        T8  random fetches, no downstream wait states
//        T9  random fetches, address and data wait states downstream
//        T10 snoops (FEAT-015 step 5): a store clears its index; outside the window it
//            does nothing; on the line being filled it poisons the fill; on another
//            index it does not; in the cycles before a burst's hit is known (HIT_PIPE has one
//            more) it, or an invalidate, makes the burst a miss
//
//        T11 line port: a lookup returns a valid line's words and misses an invalid,
//            uncached, other-tag or out-of-window line, a snooped line, and never reaches
//            the bus; T8/T9 mix random lookups in
//
//      Mutants (each must FAIL): +MUT_NO_SNOOP, +MUT_LINE_NO_VALID (the line port ignores
//      the valid bits), and a source mutant built by
//      `make icache_check` in which a snoop of the line being filled does not poison it.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module icache_4kb_tb #(parameter bit HIT_PIPE = 1'b0);

    localparam int NUM_LINES = 256;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input string name, input bit ok);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s  (t=%0t)", name, $time);
        end
    endtask

    //-------------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------------
    logic        invalidate = 1'b0;
    logic        lreq = 1'b0, lcach = 1'b1;     // line port (FEAT-039 step 3)
    logic [31:0] laddr = '0;
    wire         lhit;
    wire [127:0] ldata;
    logic        snoop = 1'b0;
    logic [31:0] snoop_addr = '0;
    initial begin
        if ($test$plusargs("MUT_NO_SNOOP"))        force u_dut.snp_c      = 1'b0;
        if ($test$plusargs("MUT_LINE_NO_VALID"))   force u_dut.o_line_hit = u_dut.lreq_q && (u_dut.tag_q == u_dut.ltag_q);
    end
    logic [31:0] i_HADDR  = '0;
    logic [1:0]  i_HTRANS = 2'b00;
    logic [3:0]  i_HPROT  = 4'b1011;    // Cacheable unless a test clears bit 3
    wire  [31:0] i_HRDATA;
    wire         i_HREADY;
    wire  [31:0] o_HADDR;
    wire  [1:0]  o_HTRANS;
    wire         o_HWRITE;
    wire  [2:0]  o_HSIZE;
    wire  [3:0]  o_HPROT;
    wire  [31:0] o_HWDATA;
    logic [31:0] o_HRDATA;
    logic        o_HREADY;

    icache_4kb #(.HIT_PIPE(HIT_PIPE)) u_dut (
        .clk(clk), .rst_n(rst_n), .i_invalidate(invalidate),
        .i_snoop(snoop), .i_snoop_addr(snoop_addr),
        .i_line_req(lreq), .i_line_addr(laddr), .i_line_cacheable(lcach),
        .o_line_hit(lhit), .o_line_data(ldata),
        .i_HADDR(i_HADDR), .i_HWRITE(1'b0), .i_HSIZE(3'b010), .i_HTRANS(i_HTRANS),
        .i_HPROT(i_HPROT), .i_HWDATA(32'b0), .i_HRDATA(i_HRDATA), .i_HREADY(i_HREADY),
        .o_HADDR(o_HADDR), .o_HWRITE(o_HWRITE), .o_HSIZE(o_HSIZE), .o_HTRANS(o_HTRANS),
        .o_HPROT(o_HPROT), .o_HWDATA(o_HWDATA), .o_HRDATA(o_HRDATA), .o_HREADY(o_HREADY)
    );

    //-------------------------------------------------------------------------------
    // Downstream memory and AHB slave
    //-------------------------------------------------------------------------------
    int unsigned mem_ver = 0;
    function automatic logic [31:0] mem_word(input logic [31:0] a);
        mem_word = {a[31:2], 2'b00} * 32'h9E37_79B1 ^ {mem_ver[15:0], 16'hA5C3} ^ a[31:2];
    endfunction

    int data_wait_cfg = 0;
    int addr_wait_cfg = 0;
    int ds_acc        = 0;        // beats accepted by the slave
    int ds_req_cycles = 0;        // cycles with o_HTRANS asserted
    logic [31:0] ds_last_addr;
    logic        ds_dp;
    int          ds_wait_left;
    int          ds_aw_left;
    logic [31:0] ds_addr_r;

    always_comb begin
        o_HREADY = 1'b1;
        if (ds_dp && ds_wait_left != 0) o_HREADY = 1'b0;
        if (o_HTRANS[1] && !ds_dp && ds_aw_left != 0) o_HREADY = 1'b0;
        o_HRDATA = mem_word(ds_addr_r);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ds_dp        <= 1'b0;
            ds_wait_left <= 0;
            ds_aw_left   <= 0;
            ds_addr_r    <= '0;
        end else begin
            if (o_HTRANS[1]) ds_req_cycles <= ds_req_cycles + 1;
            if (ds_dp && ds_wait_left != 0) begin
                ds_wait_left <= ds_wait_left - 1;
            end else if (o_HTRANS[1] && !ds_dp && ds_aw_left != 0) begin
                ds_aw_left <= ds_aw_left - 1;
            end else begin
                ds_dp      <= 1'b0;
                ds_aw_left <= addr_wait_cfg;
                if (o_HTRANS[1]) begin
                    ds_dp        <= 1'b1;
                    ds_wait_left <= data_wait_cfg;
                    ds_addr_r    <= o_HADDR;
                    ds_last_addr <= o_HADDR;
                    ds_acc       <= ds_acc + 1;
                end
            end
        end
    end

    //-------------------------------------------------------------------------------
    // Master: one line fetch the way instruction_memory issues it. Drive just after a
    // clock edge, sample at the falling edge.
    //-------------------------------------------------------------------------------
    task automatic advance();
        @(posedge clk);
        #1;
    endtask

    task automatic fetch_line(input logic [31:0] base, output logic [127:0] w, output int cycles);
        bit ok;
        cycles = 0;
        for (int b = 0; b < 4; b++) begin
            i_HADDR  = base + 32'(4 * b);
            i_HTRANS = (b == 0) ? 2'b10 : 2'b11;
            ok = 1'b0;
            while (!ok) begin
                @(negedge clk);
                cycles++;
                ok = i_HREADY;
                advance();
            end
            i_HTRANS = 2'b00;
            ok = 1'b0;
            while (!ok) begin
                @(negedge clk);
                cycles++;
                ok = i_HREADY;
                if (ok) w[32*b +: 32] = i_HRDATA;
                advance();
            end
        end
        advance();            // the core's idle cycle between lines
    endtask

    // A burst cut short after nbeats beats (never completes a line)
    task automatic fetch_partial(input logic [31:0] base, input int nbeats);
        bit ok;
        for (int b = 0; b < nbeats; b++) begin
            i_HADDR  = base + 32'(4 * b);
            i_HTRANS = (b == 0) ? 2'b10 : 2'b11;
            ok = 1'b0;
            while (!ok) begin
                @(negedge clk);
                ok = i_HREADY;
                advance();
            end
            i_HTRANS = 2'b00;
            ok = 1'b0;
            while (!ok) begin
                @(negedge clk);
                ok = i_HREADY;
                advance();
            end
        end
        advance();
    endtask

    //-------------------------------------------------------------------------------
    // Reference model
    //-------------------------------------------------------------------------------
    bit          m_valid [NUM_LINES];
    logic [19:0] m_tag   [NUM_LINES];
    logic [127:0] m_data [NUM_LINES];
    bit          m_sweeping = 1'b0;

    function automatic bit m_cacheable(input logic [31:0] a);
        m_cacheable = i_HPROT[3] && ((a & 32'hF000_0000) == 32'h0000_0000);
    endfunction

    function automatic logic [127:0] mem_line(input logic [31:0] base);
        for (int b = 0; b < 4; b++) mem_line[32*b +: 32] = mem_word(base + 32'(4 * b));
    endfunction

    task automatic m_clear();
        for (int i = 0; i < NUM_LINES; i++) m_valid[i] = 1'b0;
    endtask

    int hit_cycles_seen = 0;
    int fetch_cnt = 0;

    // Fetch a line, check the words, the downstream beat count and (for hits) the timing.
    // exp_cached = 0 forces a forwarded fetch in the model (sweep in progress).
    task automatic fetch_and_check(input string tag, input logic [31:0] base, input bit allow_fill = 1'b1);
        logic [127:0] got, exp_w;
        int cycles, acc0, req0, exp_acc, idx;
        bit hit;
        idx = int'(base[11:4]);
        hit = m_cacheable(base) && allow_fill && m_valid[idx] && m_tag[idx] == base[31:12];
        acc0 = ds_acc;
        req0 = ds_req_cycles;
        exp_w   = hit ? m_data[idx] : mem_line(base);
        exp_acc = hit ? 0 : 4;
        fetch_line(base, got, cycles);
        fetch_cnt++;
        check({tag, ": words"}, got === exp_w);
        check({tag, ": downstream beats"}, ds_acc - acc0 == exp_acc);
        if (hit) begin
            check({tag, ": hit makes no bus request"}, ds_req_cycles == req0);
            check($sformatf("%s: hit takes %0d cycles", tag, 9 + HIT_PIPE), cycles == 9 + HIT_PIPE);
            hit_cycles_seen++;
        end
        if (!hit && m_cacheable(base) && allow_fill) begin
            m_valid[idx] = 1'b1;
            m_tag[idx]   = base[31:12];
            m_data[idx]  = exp_w;
        end
    endtask

    // Line port lookup (FEAT-039 step 3): request in one cycle, answer in the next. The
    // answer must match the model, and a lookup must not reach the bus or change state.
    int lookups = 0, lookup_hits = 0;
    task automatic lookup_and_check(input string tag, input logic [31:0] base, input bit cached = 1'b1);
        int idx, acc0;
        bit exp_hit;
        idx     = int'(base[11:4]);
        exp_hit = cached && ((base & 32'hF000_0000) == 32'h0000_0000) && m_valid[idx] && m_tag[idx] == base[31:12];
        acc0    = ds_acc;
        laddr   = base;
        lcach   = cached;
        lreq    = 1'b1;
        advance();
        lreq    = 1'b0;
        check({tag, ": line port hit/miss"}, lhit === exp_hit);
        if (exp_hit) check({tag, ": line port words"}, ldata === m_data[idx]);
        advance();
        check({tag, ": line port makes no bus access"}, ds_acc == acc0);
        lookups++;
        if (exp_hit) lookup_hits++;
    endtask

    task automatic pulse_snoop(input logic [31:0] a);
        snoop_addr = a;
        snoop      = 1'b1;
        advance();
        snoop      = 1'b0;
    endtask

    // A short pause between tests (valid bits clear in one cycle; there is no sweep)
    task automatic wait_sweep();
        repeat (NUM_LINES + 16) @(posedge clk);
        #1;
    endtask

    task automatic pulse_invalidate();
        invalidate = 1'b1;
        advance();
        invalidate = 1'b0;
    endtask

    //-------------------------------------------------------------------------------
    // Tests
    //-------------------------------------------------------------------------------
    int unsigned rng = 32'h1234_5678;
    function automatic int unsigned next_rand();
        rng = rng * 32'd1664525 + 32'd1013904223;
        next_rand = rng >> 8;
    endfunction

    logic [127:0] w_dummy;
    int           c_dummy;

    initial begin
        m_clear();
        ds_last_addr = '0;
        repeat (4) @(posedge clk);
        #1;
        rst_n = 1'b1;
        advance();

        // T1: right after reset every line is invalid; the first fetch fills
        fetch_and_check("T1 first fetch after reset: miss", 32'h0000_2000);
        fetch_and_check("T1 then hits", 32'h0000_2000);

        // T2: miss, then hits
        fetch_and_check("T2 miss", 32'h0000_1230);
        fetch_and_check("T2 hit", 32'h0000_1230);
        fetch_and_check("T2 hit again", 32'h0000_1230);
        fetch_and_check("T2 next line miss", 32'h0000_1240);
        fetch_and_check("T2 first line still hits", 32'h0000_1230);

        // T3: 4 KB apart is the same index
        fetch_and_check("T3 A", 32'h0000_3100);
        fetch_and_check("T3 B evicts A", 32'h0000_4100);
        fetch_and_check("T3 A misses again", 32'h0000_3100);
        fetch_and_check("T3 A hits", 32'h0000_3100);
        fetch_and_check("T3 B misses", 32'h0000_4100);

        // T4: outside the window (boot ROM, kseg1 physical, and a high address)
        fetch_and_check("T4 boot ROM 1", 32'h1FC0_0000);
        fetch_and_check("T4 boot ROM 2", 32'h1FC0_0000);
        fetch_and_check("T4 high 1", 32'hBFC0_0010);
        fetch_and_check("T4 high 2", 32'hBFC0_0010);
        fetch_and_check("T4 window edge hits", 32'h0FFF_FFF0);
        fetch_and_check("T4 window edge hits again", 32'h0FFF_FFF0);
        fetch_and_check("T4 just above the window", 32'h1000_0000);
        fetch_and_check("T4 just above the window again", 32'h1000_0000);

        // T4b: uncached bursts (HPROT[3]=0) inside the window
        fetch_and_check("T4b prime a line", 32'h0000_0900);
        i_HPROT = 4'b0011;
        fetch_and_check("T4b uncached on a valid line: forwarded", 32'h0000_0900);
        fetch_and_check("T4b uncached miss", 32'h0000_0A00);
        i_HPROT = 4'b1011;
        fetch_and_check("T4b cached again: primed line still hits", 32'h0000_0900);
        fetch_and_check("T4b uncached miss did not fill", 32'h0000_0A00);

        // T5: stale words until invalidated
        fetch_and_check("T5 fill", 32'h0000_0500);
        mem_ver = mem_ver + 1;
        fetch_and_check("T5 hit returns the old words", 32'h0000_0500);
        pulse_invalidate();
        m_clear();
        wait_sweep();
        fetch_and_check("T5 after invalidate: new words", 32'h0000_0500);
        fetch_and_check("T5 after invalidate: hit", 32'h0000_0500);

        // T6: right after an invalidate the line misses and fills again
        fetch_and_check("T6 prime", 32'h0000_0700);
        pulse_invalidate();
        m_clear();
        fetch_and_check("T6 right after invalidate: miss", 32'h0000_0700);
        fetch_and_check("T6 then hits", 32'h0000_0700);

        // T7: invalidate while the line is being filled
        data_wait_cfg = 3;
        mem_ver = mem_ver + 1;
        fork
            begin
                fetch_line(32'h0000_0900, w_dummy, c_dummy);
            end
            begin
                repeat (12) @(posedge clk);
                #1;
                pulse_invalidate();
            end
        join
        check("T7 fill interrupted by invalidate: words", w_dummy === mem_line(32'h0000_0900));
        m_clear();
        wait_sweep();
        data_wait_cfg = 0;
        fetch_and_check("T7 line is invalid afterwards", 32'h0000_0900);
        fetch_and_check("T7 and then fills normally", 32'h0000_0900);

        // T7b: invalidate early in a long fill
        data_wait_cfg = 100;
        fork
            begin
                fetch_line(32'h0000_0B00, w_dummy, c_dummy);
            end
            begin
                repeat (20) @(posedge clk);
                #1;
                pulse_invalidate();
            end
        join
        check("T7b words", w_dummy === mem_line(32'h0000_0B00));
        m_clear();
        data_wait_cfg = 0;
        fetch_and_check("T7b line is invalid afterwards", 32'h0000_0B00);

        // T7c: a cut-short burst clears the line it started on and validates nothing
        fetch_and_check("T7c fill A", 32'h0000_0C00);
        fetch_partial(32'h0000_1C00, 2);
        m_valid[int'(32'h0000_0C00 >> 4) & 255] = 1'b0;
        fetch_and_check("T7c A was cleared", 32'h0000_0C00);
        fetch_partial(32'h0000_1C00, 3);
        fetch_and_check("T7c B was not validated", 32'h0000_1C00);

        // T8 / T9: random lines in a window larger than the cache, with some outside it
        for (int pass = 0; pass < 2; pass++) begin
            data_wait_cfg = pass * 2;
            addr_wait_cfg = pass * 3;
            for (int n = 0; n < 700; n++) begin
                logic [31:0] a;
                int line;
                line = int'(next_rand() % 600);
                if (next_rand() % 2 == 0) line = line % 40;
                a = 32'(line) * 16;
                if (next_rand() % 8 == 0) a = a + 32'h1000_0000;      // outside the window
                if (next_rand() % 4 == 0)
                    lookup_and_check($sformatf("T%0d random lookup %0d", 8 + pass, n), a, next_rand() % 8 != 0);
                else
                    fetch_and_check($sformatf("T%0d random %0d", 8 + pass, n), a);
            end
            // Randomly invalidate in between
            pulse_invalidate();
            m_clear();
            wait_sweep();
            mem_ver = mem_ver + 1;
        end

        // T10a: a snoop clears its index without reading the tag (a different line on the
        // same index is enough)
        fetch_and_check("T10a prime", 32'h0000_0D00);
        fetch_and_check("T10a hits", 32'h0000_0D00);
        pulse_snoop(32'h0000_1D04);
        m_valid[int'(32'h0000_0D00 >> 4) & 255] = 1'b0;
        fetch_and_check("T10a after snoop of its index: miss", 32'h0000_0D00);
        fetch_and_check("T10a then hits", 32'h0000_0D00);

        // T10b: a snoop outside the window changes nothing
        pulse_snoop(32'h1000_0D00);
        fetch_and_check("T10b snoop outside the window: still a hit", 32'h0000_0D00);

        // T10c: a snoop of the line being filled poisons the fill
        data_wait_cfg = 3;
        fork
            begin
                fetch_line(32'h0000_0E00, w_dummy, c_dummy);
            end
            begin
                repeat (12) @(posedge clk);
                #1;
                pulse_snoop(32'h0000_0E08);
            end
        join
        check("T10c words", w_dummy === mem_line(32'h0000_0E00));
        data_wait_cfg = 0;
        m_valid[int'(32'h0000_0E00 >> 4) & 255] = 1'b0;
        fetch_and_check("T10c line is invalid afterwards", 32'h0000_0E00);

        // T10d: a snoop of another index during a fill does not poison it
        data_wait_cfg = 3;
        fork
            begin
                fetch_line(32'h0000_0F00, w_dummy, c_dummy);
            end
            begin
                repeat (12) @(posedge clk);
                #1;
                pulse_snoop(32'h0000_0F10);
            end
        join
        data_wait_cfg = 0;
        m_valid[int'(32'h0000_0F00 >> 4) & 255] = 1'b1;
        m_tag[int'(32'h0000_0F00 >> 4) & 255]   = 20'h00000;
        m_data[int'(32'h0000_0F00 >> 4) & 255]  = mem_line(32'h0000_0F00);
        fetch_and_check("T10d line on another index still validated: hit", 32'h0000_0F00);

        // T10e: a snoop or an invalidate in the cycle a burst's tags are read, or in the cycle
        // HIT_PIPE compares them, clears the line before the hit is taken: a miss
        for (int k = 0; k <= 32'(HIT_PIPE); k++)
            for (int inv = 0; inv < 2; inv++) begin
                int acc0;
                fetch_line(32'h0000_0A00, w_dummy, c_dummy);
                acc0 = ds_acc;
                fetch_line(32'h0000_0A00, w_dummy, c_dummy);
                check("T10e primed: a hit", ds_acc == acc0);
                acc0 = ds_acc;
                fork
                    fetch_line(32'h0000_0A00, w_dummy, c_dummy);
                    begin
                        repeat (k) advance();
                        if (inv != 0) begin invalidate = 1'b1; advance(); invalidate = 1'b0; end
                        else          pulse_snoop(32'h0000_0A08);
                    end
                join
                check($sformatf("T10e %s in cycle %0d of a fetch: a miss", (inv != 0) ? "invalidate" : "snoop", k),
                      ds_acc - acc0 == 4);
                check("T10e words", w_dummy === mem_line(32'h0000_0A00));
            end
        m_clear();                                          // the invalidates cleared every line
        m_valid[int'(32'h0000_0A00 >> 4) & 255] = 1'b1;
        m_tag[int'(32'h0000_0A00 >> 4) & 255]   = 20'h00000;
        m_data[int'(32'h0000_0A00 >> 4) & 255]  = mem_line(32'h0000_0A00);

        // T11: line port lookups (FEAT-039 step 3)
        fetch_and_check("T11 prime", 32'h0000_0600);
        lookup_and_check("T11 lookup of a valid line: hit, its words", 32'h0000_0600);
        lookup_and_check("T11 lookup again (a lookup changes nothing)", 32'h0000_0600);
        fetch_and_check("T11 AHB fetch still hits", 32'h0000_0600);
        lookup_and_check("T11 lookup of an invalid line: miss", 32'h0000_0610);
        lookup_and_check("T11 lookup with the same index, other tag: miss", 32'h0000_1600);
        lookup_and_check("T11 uncached lookup of a valid line: miss", 32'h0000_0600, 1'b0);
        lookup_and_check("T11 lookup outside the window: miss", 32'h1000_0600);
        pulse_snoop(32'h0000_0604);
        m_valid[int'(32'h0000_0600 >> 4) & 255] = 1'b0;
        lookup_and_check("T11 lookup after a snoop of the line: miss", 32'h0000_0600);
        pulse_invalidate();
        m_clear();
        fetch_and_check("T11 refill", 32'h0000_0600);
        lookup_and_check("T11 lookup after the refill: hit", 32'h0000_0600);

        check("random runs produced hits", hit_cycles_seen > 100);
        check("random lookups produced hits", lookup_hits > 20);
        $display("INFO: %0d line port lookups, %0d hits", lookups, lookup_hits);
        $display("INFO: %0d fetches, %0d hits", fetch_cnt, hit_cycles_seen);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: icache_4kb_tb");
        else               $fatal(1, "FAIL: icache_4kb_tb (%0d checks)", fail_cnt);
        $finish;
    end

    initial begin
        #50ms;
        $fatal(1, "icache_4kb_tb: timeout");
    end

endmodule
