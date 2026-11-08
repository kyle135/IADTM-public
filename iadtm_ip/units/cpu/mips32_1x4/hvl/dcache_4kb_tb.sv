//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dcache_4kb_tb.sv
//  Module:      dcache_4kb_tb
//  Description:
//      dcache_4kb against a reference model (FEAT-015 step 4). The core side is driven
//      the way data_memory drives it: an address phase, a data phase held until HREADY,
//      then an idle cycle. The downstream slave inserts data-phase wait states and, like
//      the arbiter, can refuse an address phase. The cache is the only writer, so every
//      load must return what memory holds; the model also predicts hit or miss, the
//      downstream beats and the hit timing.
//        T1  reset sweep: requests are forwarded and fill nothing
//        T2  load miss fills the line; loads of all four words then hit with no wait
//        T3  conflict: two lines on one index evict each other
//        T4  uncached (HPROT[3]=0) and out-of-window loads are forwarded and never fill
//        T5  stores: byte, half and word update a cached line; the line stays valid
//        T6  unaligned word store (SWL/SWR) drops the line
//        T7  uncached store to a cached line (kseg1 alias) keeps the line current
//        T8  store miss does not allocate
//        T9  invalidate clears every line; requests during the sweep are forwarded
//        T10 invalidate during a slow fill that outlasts the sweep: the line stays invalid
//        T11 random traffic, no wait states
//        T12 random traffic, data-phase wait states and refused address phases
//
//      Mutants (each must FAIL): +MUT_NO_MERGE (store hits do not update the line),
//      +MUT_NO_DROP (unaligned stores keep the line), +MUT_NO_POISON (a fill that saw an
//      invalidate still validates the line).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module dcache_4kb_tb;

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
            if (fail_cnt <= 20) $display("FAIL: %s  (t=%0t)", name, $time);
        end
    endtask

    //-------------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------------
    logic        invalidate = 1'b0;
    logic        c_HSEL = 1'b0, c_HWRITE = 1'b0;
    logic [31:0] c_HADDR = '0, c_HWDATA = '0;
    logic [2:0]  c_HSIZE = 3'b010;
    logic [1:0]  c_HTRANS = 2'b00;
    logic [3:0]  c_HPROT = 4'b1011;
    wire  [31:0] c_HRDATA;
    wire         c_HREADY;
    wire  [31:0] o_HADDR, o_HWDATA;
    wire         o_HWRITE;
    wire  [2:0]  o_HSIZE;
    wire  [1:0]  o_HTRANS;
    wire  [3:0]  o_HPROT;
    logic [31:0] o_HRDATA;
    logic        o_HREADY;

    dcache_4kb #(.ENABLE(1'b1)) u_dut (
        .clk(clk), .rst_n(rst_n), .i_invalidate(invalidate),
        .i_HSEL(c_HSEL), .i_HADDR(c_HADDR), .i_HWRITE(c_HWRITE), .i_HSIZE(c_HSIZE),
        .i_HTRANS(c_HTRANS), .i_HPROT(c_HPROT), .i_HWDATA(c_HWDATA),
        .i_HRDATA(c_HRDATA), .i_HREADY(c_HREADY),
        .o_HADDR(o_HADDR), .o_HWRITE(o_HWRITE), .o_HSIZE(o_HSIZE), .o_HTRANS(o_HTRANS),
        .o_HPROT(o_HPROT), .o_HWDATA(o_HWDATA), .o_HRDATA(o_HRDATA), .o_HREADY(o_HREADY));

    initial begin
        if ($test$plusargs("MUT_NO_MERGE"))  force u_dut.g_cache.st_update_c = 1'b0;
        if ($test$plusargs("MUT_NO_DROP"))   force u_dut.g_cache.st_drop_c   = 1'b0;
        if ($test$plusargs("MUT_NO_POISON")) force u_dut.g_cache.fill_done_c = u_dut.g_cache.fill_last_c && !u_dut.g_cache.sweep_r;
    end

    //-------------------------------------------------------------------------------
    // Downstream memory: SDRAM window 0x0000_0000-0x0000_3FFF and 0x1000_0000-0x1000_3FFF
    //-------------------------------------------------------------------------------
    logic [31:0] mem [0:8191];
    function automatic int midx(input logic [31:0] a);
        midx = {a[28], a[13:2]};
    endfunction

    int  max_wait   = 0;       // data-phase wait states, 0..max_wait
    int  stall_pct  = 0;       // percent of idle cycles that refuse an address phase
    bit  ds_dp      = 1'b0;
    logic [31:0] ds_addr;
    logic        ds_write;
    logic [2:0]  ds_size;
    int  ds_wait    = 0;
    bit  force_slow = 1'b0;    // T10: 100-cycle data phases
    bit  ds_stall   = 1'b0;
    int  ds_reads   = 0;
    int  ds_writes  = 0;

    always_comb begin
        if (ds_dp) o_HREADY = (ds_wait == 0);
        else       o_HREADY = !ds_stall;
    end
    assign o_HRDATA = (ds_dp && !ds_write) ? mem[midx(ds_addr)] : 32'hDEAD_BEEF;

    always @(posedge clk) begin
        if (ds_dp && ds_wait != 0) begin
            ds_wait <= ds_wait - 1;
        end else begin
            if (ds_dp && ds_write) begin
                // HSIZE-aware write, as the board SDRAM path does; word writes are aligned down
                case (ds_size)
                    3'b000: mem[midx(ds_addr)][8*ds_addr[1:0] +: 8]   = o_HWDATA[8*ds_addr[1:0] +: 8];
                    3'b001: mem[midx(ds_addr)][16*ds_addr[1] +: 16]   = o_HWDATA[16*ds_addr[1] +: 16];
                    default: mem[midx(ds_addr)]                       = o_HWDATA;
                endcase
            end
            ds_dp <= 1'b0;
            if (o_HTRANS[1] && o_HREADY) begin
                ds_dp    <= 1'b1;
                ds_addr  <= o_HADDR;
                ds_write <= o_HWRITE;
                ds_size  <= o_HSIZE;
                ds_wait  <= force_slow ? 100 : (max_wait == 0) ? 0 : $urandom_range(max_wait);
                if (o_HWRITE) ds_writes <= ds_writes + 1;
                else          ds_reads  <= ds_reads + 1;
            end
        end
        ds_stall <= (stall_pct != 0) && ($urandom_range(99) < stall_pct);
    end

    //-------------------------------------------------------------------------------
    // Core-side driver (data_memory timing)
    //-------------------------------------------------------------------------------
    task automatic access(input bit write, input logic [31:0] addr, input logic [2:0] size,
                          input bit cached, input logic [31:0] wdata,
                          output logic [31:0] rdata, output int cycles);
        @(negedge clk);
        c_HSEL   = 1'b1;
        c_HTRANS = 2'b10;
        c_HADDR  = addr;
        c_HWRITE = write;
        c_HSIZE  = size;
        c_HPROT  = cached ? 4'b1011 : 4'b0011;
        check("idle cache accepts the address phase", c_HREADY === 1'b1);
        @(negedge clk);
        c_HTRANS = 2'b00;
        c_HADDR  = '0;
        c_HWDATA = write ? wdata : 32'h0;
        cycles = 1;
        while (c_HREADY !== 1'b1) begin
            @(negedge clk);
            cycles++;
        end
        rdata = c_HRDATA;
        @(negedge clk);
        c_HSEL   = 1'b0;
        c_HWRITE = 1'b0;
        c_HWDATA = '0;
    endtask

    task automatic pulse_invalidate();
        @(negedge clk);
        invalidate = 1'b1;
        @(negedge clk);
        invalidate = 1'b0;
    endtask

    task automatic wait_sweep();
        repeat (NUM_LINES + 16) @(posedge clk);
    endtask

    //-------------------------------------------------------------------------------
    // Reference model
    //-------------------------------------------------------------------------------
    bit          m_valid [NUM_LINES];
    logic [19:0] m_tag   [NUM_LINES];
    bit          m_sweeping = 1'b0;     // set by a test while a sweep is known to run
    int          n_hit = 0, n_miss = 0, n_bypass = 0, n_store_hit = 0;

    function automatic bit in_window(input logic [31:0] a);
        in_window = (a & 32'hF000_0000) == 32'h0000_0000;
    endfunction

    task automatic m_clear();
        for (int i = 0; i < NUM_LINES; i++) m_valid[i] = 1'b0;
    endtask

    // Steer store data the way data_memory does and return the expected memory word
    function automatic logic [31:0] lanes(input logic [31:0] v, input logic [31:0] a, input logic [2:0] size);
        case (size)
            3'b000:  lanes = {4{v[7:0]}}  & (32'hFF   << (8 * a[1:0]));
            3'b001:  lanes = {2{v[15:0]}} & (32'hFFFF << (16 * a[1]));
            default: lanes = v;
        endcase
    endfunction

    // One request through the cache with every check that applies to it
    task automatic op(input string tag, input bit write, input logic [31:0] addr,
                      input logic [2:0] size, input bit cached, input logic [31:0] value = '0,
                      input bit timing = 1'b0);
        logic [31:0] got, exp;
        int cyc, r0, w0, idx;
        bit hit, cacheable, merge_ok;
        idx       = int'(addr[11:4]);
        cacheable = cached && in_window(addr) && !m_sweeping;
        hit       = m_valid[idx] && m_tag[idx] == addr[31:12];
        merge_ok  = (size == 3'b000) || (size == 3'b001 && !addr[0]) || (size == 3'b010 && addr[1:0] == 2'b00);
        r0 = ds_reads;
        w0 = ds_writes;
        exp = mem[midx(addr)];
        access(write, addr, size, cached, lanes(value, addr, size), got, cyc);
        repeat (2) @(posedge clk);     // let the downstream counters settle
        if (write) begin
            check({tag, ": store is one downstream write"}, ds_writes - w0 == 1 && ds_reads == r0);
            if (in_window(addr) && !m_sweeping && hit) n_store_hit++;
            if (in_window(addr) && !m_sweeping && hit && !merge_ok) m_valid[idx] = 1'b0;
            if (timing) check({tag, ": store takes 2 cycles"}, cyc == 2);
        end else begin
            check($sformatf("%s: load %08h = %08h (memory %08h)", tag, addr, got, exp), got === exp);
            if (cacheable && hit) begin
                n_hit++;
                check({tag, ": hit makes no downstream access"}, ds_reads == r0 && ds_writes == w0);
                if (timing) check({tag, ": hit has no wait state"}, cyc == 1);
            end else if (cacheable) begin
                n_miss++;
                check({tag, ": miss reads the line"}, ds_reads - r0 == 4);
                m_valid[idx] = 1'b1;
                m_tag[idx]   = addr[31:12];
            end else begin
                n_bypass++;
                check({tag, ": bypass is one downstream read"}, ds_reads - r0 == 1);
                if (timing) check({tag, ": bypass takes 2 cycles"}, cyc == 2);
            end
        end
    endtask

    task automatic ld(input string t, input logic [31:0] a, input bit c = 1'b1, input bit tm = 1'b0);
        op(t, 1'b0, a, 3'b010, c, '0, tm);
    endtask
    task automatic st(input string t, input logic [31:0] a, input logic [2:0] sz, input logic [31:0] v,
                      input bit c = 1'b1, input bit tm = 1'b0);
        op(t, 1'b1, a, sz, c, v, tm);
    endtask

    // 48 hot lines, as line addresses addr[13:4] = {tag[1:0], index[7:0]}: 32 on their own
    // index (tag 0), and 16 more that conflict with half of them (tag 1), so hits and
    // conflict evictions both happen
    logic [9:0] hot [48];
    initial foreach (hot[i]) hot[i] = (i < 32) ? {2'd0, 8'(i * 7)} : {2'd1, 8'((i - 32) * 14)};
    function automatic logic [31:0] rand_addr();
        logic [31:0] a;
        if ($urandom_range(3) != 0)
            a = {18'b0, hot[$urandom_range(47)], 4'b0000} | 32'($urandom_range(3) << 2);  // hot set
        else
            a = {18'b0, $urandom_range(16383)} & 32'h0000_3FFC;   // 16 KB: four lines per index
        if ($urandom_range(15) == 0) a[28] = 1'b1;           // outside the window
        rand_addr = a;
    endfunction

    task automatic random_phase(input string tag, input int n);
        logic [31:0] a;
        logic [2:0]  sz;
        int k;
        for (int i = 0; i < n; i++) begin
            a = rand_addr();
            k = $urandom_range(99);
            if (k < 55) begin
                op(tag, 1'b0, a | $urandom_range(3), 3'b010, $urandom_range(7) != 0);
            end else if (k < 97) begin
                sz = 3'($urandom_range(2));
                if (sz == 3'b001) a[1] = $urandom_range(1);
                if (sz == 3'b000) a[1:0] = $urandom_range(3);
                op(tag, 1'b1, a, sz, $urandom_range(7) != 0, $urandom());
            end else begin
                op(tag, 1'b1, a | ($urandom_range(2) + 1), 3'b010, 1'b1, $urandom());   // unaligned word
            end
            if ($urandom_range(499) == 0) begin
                pulse_invalidate();
                wait_sweep();
                m_clear();
            end
        end
    endtask

    //-------------------------------------------------------------------------------
    // Tests
    //-------------------------------------------------------------------------------
    initial begin
        foreach (mem[i]) mem[i] = $urandom();
        m_clear();
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // T1: the reset sweep is running
        m_sweeping = 1'b1;
        ld("T1 load during reset sweep", 32'h0000_2000);
        m_sweeping = 1'b0;
        wait_sweep();
        ld("T1 same line after sweep: miss", 32'h0000_2000);

        // T2: miss, then hits on all four words
        ld("T2 miss", 32'h0000_1234, 1'b1);
        for (int w = 0; w < 4; w++) ld($sformatf("T2 hit word %0d", w), 32'h0000_1230 + 4 * w, 1'b1, 1'b1);

        // T3: 4 KB apart is the same index
        ld("T3 A", 32'h0000_3100);
        ld("T3 B evicts A", 32'h0000_0100);
        ld("T3 A misses again", 32'h0000_3100);
        ld("T3 A hits", 32'h0000_3100, 1'b1, 1'b1);

        // T4: uncached and out-of-window loads
        ld("T4 uncached load on a cached line", 32'h0000_3104, 1'b0, 1'b1);
        ld("T4 uncached miss", 32'h0000_0500, 1'b0);
        ld("T4 uncached miss did not fill", 32'h0000_0500);
        ld("T4 out of window", 32'h1000_0600);
        ld("T4 out of window again", 32'h1000_0600);

        // T5: stores to a cached line
        ld("T5 prime", 32'h0000_0700);
        st("T5 byte 1",  32'h0000_0701, 3'b000, 32'h0000_00A5, 1'b1, 1'b1);
        st("T5 byte 3",  32'h0000_0703, 3'b000, 32'h0000_005A);
        st("T5 half hi", 32'h0000_0706, 3'b001, 32'h0000_BEEF);
        st("T5 word",    32'h0000_0708, 3'b010, 32'h1234_5678);
        for (int w = 0; w < 4; w++) ld($sformatf("T5 hit word %0d", w), 32'h0000_0700 + 4 * w, 1'b1, 1'b1);

        // T6: unaligned word store drops the line
        ld("T6 prime", 32'h0000_0800);
        st("T6 unaligned word", 32'h0000_0805, 3'b010, 32'hCAFE_F00D);
        ld("T6 line dropped: miss", 32'h0000_0804);

        // T7: uncached store to a cached line
        ld("T7 prime", 32'h0000_0900);
        st("T7 uncached store", 32'h0000_0904, 3'b010, 32'h0BAD_F00D, 1'b0);
        ld("T7 cached load sees it (hit)", 32'h0000_0904, 1'b1, 1'b1);

        // T8: store miss does not allocate
        st("T8 store miss", 32'h0000_0A00, 3'b010, 32'h7777_0000);
        ld("T8 load misses", 32'h0000_0A00);

        // T9: invalidate; a request during the sweep is forwarded
        ld("T9 prime", 32'h0000_0B00);
        pulse_invalidate();
        m_clear();
        m_sweeping = 1'b1;
        ld("T9 during sweep: forwarded", 32'h0000_0B00);
        st("T9 store during sweep", 32'h0000_0B04, 3'b010, 32'h0101_0101);
        m_sweeping = 1'b0;
        wait_sweep();
        ld("T9 after sweep: miss", 32'h0000_0B00);

        // T10: invalidate early in a fill whose beats outlast the sweep; memory changes
        // under it (as another master's store would). The line must not become valid.
        fork
            begin
                ld_slow();
            end
            begin
                wait (o_HTRANS == 2'b10 && o_HADDR == 32'h0000_0C00);
                @(negedge clk);
                invalidate = 1'b1;
                @(negedge clk);
                invalidate = 1'b0;
                // Word 0 has been read once beat 1 is addressed; change it under the fill
                wait (o_HTRANS == 2'b11 && o_HADDR == 32'h0000_0C04);
                mem[midx(32'h0000_0C00)] = 32'h5EED_0C00;
            end
        join
        wait_sweep();
        ld("T10 fill that saw an invalidate left the line invalid", 32'h0000_0C00);

        // T11 / T12: random traffic
        random_phase("T11", 3000);
        max_wait  = 3;
        stall_pct = 30;
        random_phase("T12", 3000);
        max_wait  = 0;
        stall_pct = 0;

        $display("----");
        $display("INFO: %0d checks passed, %0d failed; %0d downstream reads, %0d writes",
                 pass_cnt, fail_cnt, ds_reads, ds_writes);
        $display("INFO: loads: %0d hits, %0d misses, %0d bypassed; %0d stores hit a cached line",
                 n_hit, n_miss, n_bypass, n_store_hit);
        if (fail_cnt == 0) $display("PASS: dcache_4kb_tb");
        else               $display("FAIL: dcache_4kb_tb");
        $finish;
    end

    // T10 helper: a load miss with 100-cycle data phases (four beats outlast the sweep)
    task automatic ld_slow();
        logic [31:0] got;
        int cyc;
        force_slow = 1'b1;
        access(1'b0, 32'h0000_0C00, 3'b010, 1'b1, '0, got, cyc);
        force_slow = 1'b0;
        // The load itself returns whatever arrived; only the line state matters here
        m_valid[int'(32'h0000_0C00 >> 4) & 8'hFF] = 1'b0;
        check("T10 slow fill took longer than the sweep", cyc > NUM_LINES);
    endtask


endmodule
