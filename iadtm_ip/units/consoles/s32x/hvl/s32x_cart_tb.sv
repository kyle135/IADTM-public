// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for s32x_cart: a Mega Drive and an SH-2 that use one cartridge (RAM here, so
//  that writes can be seen) at random, then both without a pause. Two cartridges: one
//  that answers two clocks after its address with i_ready tied high, and one that says when
//  its word is there (1 to 12 clocks) and gives wrong data until then. Named checks:
//    data      every read returns the newest word
//    writes    each write reaches the cartridge once, with its enables, in order
//    rv        with RV = 1 no SH-2 cycle ends, and the Mega Drive never waits
//    alone     without the SH-2 the Mega Drive waits only for the cartridge itself
//    hold      a Mega Drive read that goes on after its word came keeps that word, and the
//              SH-2 gets the cartridge meanwhile
//    tie       a read of each side that start on one clock: the SH-2's is first
//    turns     with both asking all the time, a Mega Drive read waits for one SH-2 cycle
//              at most, and the SH-2 is served between Mega Drive reads
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_cart_tb;
    logic clk = 1'b0, rst_n = 1'b0, rv = 1'b0, waits = 1'b0;
    always #9.312 clk = ~clk;

    logic        m_rd = 0, m_wr = 0, s_req = 0, s_we = 0;
    logic [21:1] m_adr = 0, s_adr = 0, adr;
    logic [ 1:0] m_be = 0, s_be = 0, be;
    logic [15:0] m_wdat = 0, s_wdat = 0, wdat, rdat, m_dat, s_dat;
    logic        m_ready, s_ready, rd, wr, ready;

    s32x_cart dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_rv ( rv ),
        .i_m_rd ( m_rd ), .i_m_wr ( m_wr ), .i_m_adr ( m_adr ), .i_m_be ( m_be ), .i_m_dat ( m_wdat ),
        .o_m_dat ( m_dat ), .o_m_ready ( m_ready ),
        .i_s_req ( s_req ), .i_s_we ( s_we ), .i_s_adr ( s_adr ), .i_s_be ( s_be ), .i_s_dat ( s_wdat ),
        .o_s_dat ( s_dat ), .o_s_ready ( s_ready ),
        .o_rd ( rd ), .o_wr ( wr ), .o_adr ( adr ), .o_be ( be ), .o_dat ( wdat ), .i_dat ( rdat ), .i_ready ( ready ) );

    int failures = 0;
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 30) $display("[s32x_cart_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The cartridge: 64 words; the Mega Drive writes the even ones, the SH-2 the odd ones
    //-----------------------------------------------------------------------------------
    logic [15:0] mem [64], m_ref [64];
    logic [15:0] q, q1;
    logic [21:1] adr_q = 0;
    logic        rd_q = 0;
    int          cnt = 0, dly = 0, n_wr = 0, n_asked = 0;
    initial for (int i = 0; i < 64; i++) begin mem[i] = 16'(i * 1237); m_ref[i] = mem[i]; end
    wire same = rd_q && (adr_q == adr);
    always @(posedge clk) begin : CARTRIDGE
        q1    <= mem[adr[6:1]];
        q     <= q1;
        adr_q <= adr;
        rd_q  <= rd;
        cnt   <= same ? cnt + 1 : 0;
        if (!same) dly <= $urandom_range(0, 11);
        if (wr) begin
            n_wr++;
            check(be != 0, "writes", "no byte");
            if (be[1]) mem[adr[6:1]][15:8] <= wdat[15:8];
            if (be[0]) mem[adr[6:1]][ 7:0] <= wdat[ 7:0];
        end
    end : CARTRIDGE
    wire there = rd && same && cnt >= dly + 1;
    assign ready = !waits || there;
    assign rdat  = (waits && !there) ? ~q : q;

    //-----------------------------------------------------------------------------------
    // The two users
    //-----------------------------------------------------------------------------------
    int n_s = 0, worst_m = 0, t_m = 0;
    task automatic md_read(input int a, output int t);
        t = 0;
        #1 m_rd = 1; m_adr = 21'(a);
        // i_ready tied high promises the word two clocks after the address
        do begin @(posedge clk); t++; end while (!(m_ready && t >= 3));
        check(m_dat === m_ref[a], "data", $sformatf("Mega Drive read %0d: %h, want %h", a, m_dat, m_ref[a]));
    endtask
    // Hold the read for n more clocks: still ready, still the same word (or a newer one)
    task automatic md_hold(input int a, input logic [15:0] was, input int n);
        repeat (n) begin
            @(posedge clk);
            check(m_ready && m_dat === was, "hold", $sformatf("word %0d became %h (ready %0d), was %h", a, m_dat, m_ready, was));
        end
    endtask
    task automatic md_write(input int a);
        #1 m_rd = 0; m_wr = 1; m_adr = 21'(a); m_be = 2'($urandom_range(1, 3)); m_wdat = 16'($urandom());
        if (m_be[1]) m_ref[a][15:8] = m_wdat[15:8];
        if (m_be[0]) m_ref[a][ 7:0] = m_wdat[ 7:0];
        n_asked++;
        @(posedge clk);
        #1 m_wr = 0; m_adr = 21'($urandom_range(0, 63)); m_wdat = 16'($urandom()); m_be = 2'b00;
    endtask
    task automatic sh_cycle(input int a, input bit w);
        logic [15:0] was;                       // The other may write the word meanwhile
        was = m_ref[a];
        #1 s_req = 1; s_we = w; s_adr = 21'(a); s_be = 2'($urandom_range(1, 3)); s_wdat = 16'($urandom());
        do @(posedge clk); while (!s_ready);
        n_s++;
        check(!rv, "rv", "an SH-2 cycle ended with RV = 1");
        if (w) begin
            if (s_be[1]) m_ref[a][15:8] = s_wdat[15:8];
            if (s_be[0]) m_ref[a][ 7:0] = s_wdat[ 7:0];
            n_asked++;
        end
        else check(s_dat === m_ref[a] || s_dat === was, "data", $sformatf("SH-2 read %0d: %h, want %h", a, s_dat, m_ref[a]));
        #1 s_req = 0;
    endtask

    initial begin : MAIN
        int t, n0, worst;
        bit stop;
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        for (int mode = 0; mode < 2; mode++) begin
            waits = mode[0];
            stop  = 0;
            // random; the 68000's cycles are at least 28 clocks apart, its DMA's reads are not
            fork
                begin
                    automatic int tt, a;
                    repeat (20000) begin
                        @(posedge clk);
                        a = $urandom_range(0, 63);
                        if (m_rd && a == int'(m_adr)) a ^= 1;   // The same level and address: one read
                        if ($urandom_range(0, 3) == 0) begin
                            md_write(a & ~1);
                            repeat (36) @(posedge clk);
                        end
                        else begin
                            md_read(a, tt);
                            if ($urandom_range(0, 2) == 0) md_hold(a, m_dat, $urandom_range(1, 40));
                            if ($urandom_range(0, 1) == 0) begin
                                #1 m_rd = 0;
                                repeat ($urandom_range(1, 30)) @(posedge clk);
                            end
                        end
                    end
                    #1 m_rd = 0;
                    stop = 1;
                end
                while (!stop) begin
                    automatic int a;
                    a = $urandom_range(0, 63);
                    @(posedge clk);
                    if ($urandom_range(0, 3) == 0) sh_cycle(a | 1, 1);
                    else                           sh_cycle(a, 0);
                    repeat ($urandom_range(0, 12)) @(posedge clk);
                end
            join
            repeat (30) @(posedge clk);
            for (int i = 0; i < 64; i++)
                check(mem[i] === m_ref[i], "writes", $sformatf("word %0d is %h, want %h", i, mem[i], m_ref[i]));
            check(n_wr == n_asked, "writes", $sformatf("%0d at the cartridge, %0d asked for", n_wr, n_asked));

            // alone, then RV with the SH-2 asking: no difference for the Mega Drive
            waits = 0;
            for (int part = 0; part < 2; part++) begin
                rv = part[0];
                if (part == 1) begin #1 s_req = 1; s_we = 0; s_adr = 21'd5; end
                repeat (200) begin
                    @(posedge clk); md_read($urandom_range(0, 63), t);
                    check(t == 3, part == 0 ? "alone" : "rv", $sformatf("a Mega Drive read took %0d clocks", t));
                    #1 m_rd = 0;
                    repeat (3) begin @(posedge clk); check(!(rv && s_ready), "rv", "the SH-2 was answered"); end
                end
            end
            @(posedge clk);
            #1 s_req = 0; rv = 0;
            repeat (30) @(posedge clk);

            // hold and tie
            waits = mode[0];
            for (int k = 0; k < 200; k++) begin
                automatic int a = $urandom_range(0, 63), b = $urandom_range(0, 63);
                automatic int at_m = 0, at_s = 0, c = 0;
                automatic logic [15:0] w;
                @(posedge clk); md_read(a, t);
                w = m_dat; n0 = n_s;
                fork
                    md_hold(a, w, 60);
                    repeat (2) sh_cycle(b, 0);
                join
                check(n_s == n0 + 2, "hold", "the SH-2 did not get the cartridge");
                #1 m_rd = 0;
                repeat (4) @(posedge clk);
                #1 m_rd = 1; m_adr = 21'(a); s_req = 1; s_we = 0; s_adr = 21'(b);
                while (at_m == 0 || at_s == 0) begin
                    @(posedge clk); c++;
                    if (s_ready && at_s == 0) begin at_s = c; check(s_dat === m_ref[b], "tie", "the SH-2's word"); #1 s_req = 0; end
                    else if (m_ready && c >= 3 && at_m == 0) begin at_m = c; check(m_dat === m_ref[a], "tie", "the Mega Drive's word"); end
                end
                check(at_s < at_m, "tie", $sformatf("the SH-2 after %0d clocks, the Mega Drive after %0d", at_s, at_m));
                #1 m_rd = 0;
                repeat (4) @(posedge clk);
            end

            // turns
            waits = mode[0]; stop = 0; worst = 0; n0 = n_s;
            fork
                begin
                    automatic int tt;
                    repeat (3000) begin
                        @(posedge clk); md_read($urandom_range(0, 63), tt);
                        if (tt > worst) worst = tt;
                        #1 m_rd = 0; @(posedge clk);
                    end
                    stop = 1;
                end
                while (!stop) sh_cycle($urandom_range(0, 63), 0);
            join
            // One SH-2 cycle: 2 + 14 clocks; its own: 2 + 14
            check(worst <= (waits ? 32 : 8), "turns", $sformatf("a Mega Drive read took %0d clocks", worst));
            check(n_s - n0 > 2000, "turns", $sformatf("only %0d SH-2 cycles between 3000 reads", n_s - n0));
            $display("[s32x_cart_tb]   waits %0d: longest Mega Drive read %0d clocks, %0d SH-2 cycles between 3000 reads",
                     waits, worst, n_s - n0);
            repeat (30) @(posedge clk);
        end
        if (failures != 0) $fatal(1, "[s32x_cart_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_cart_tb] PASS: data, writes, rv, alone, hold, tie, turns (%0d writes, %0d SH-2 cycles)", n_wr, n_s);
        $finish;
    end : MAIN

    initial begin #100ms; $fatal(1, "[s32x_cart_tb] FAIL: no end"); end
endmodule : s32x_cart_tb
`default_nettype wire
