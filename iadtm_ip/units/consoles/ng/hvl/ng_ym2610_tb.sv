// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_ym2610 (Gate 3: registers and timers). The bench
//  drives i_ce every third master clock, as ng_clkgen does, and counts i_ce pulses.
//  Timer periods are checked against the formula, not against the RTL's counters: a
//  timer A period is (1024 - N) x 144 i_ce pulses and a timer B period (256 - N) x
//  2304, exactly from the second period on; the first, because the prescalers run
//  freely, is up to one count (144 or 2304 pulses) short. Named checks:
//    ym_reset      status, IRQ and read-back are 0 after reset
//    ym_regs       all 256 port A registers written; $00-$0F read back, the rest read 0;
//                  port B writes and both address latches kept apart
//    ym_status     port 0 is the flags, ports 2 and 3 read 0; /IRQ is low exactly while a
//                  flag is set, checked every clock
//    ym_timer_a    N = 1023, 1000, 513 and 0: four periods each
//    ym_timer_b    N = 255, 254 and 250: three periods each
//    ym_enable     a loaded timer without its enable sets no flag; enabled mid-run, it
//                  flags at its next overflow, in phase with the load
//    ym_flag_reset each reset bit clears only its flag, and the timer keeps running
//    ym_stop       load 0 stops a timer: no flag for two periods; a new load restarts it
//    ym_reload     a new N written while running takes effect from the next overflow
//    ym_both       timers A and B together, each at its own period
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_ym2610_tb;

    localparam int TA_CE = 144;                 // i_ce pulses per timer A count
    localparam int TB_CE = 144 * 16;            // i_ce pulses per timer B count

    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       ce = 1'b0;
    logic       wr = 1'b0;
    logic [1:0] a = 2'd0;
    logic [7:0] wdat = 8'd0;
    logic [7:0] rdat;
    logic       irq_n, tick_a;
    logic [1:0] flags;
    logic [7:0] mode;

    always #20.69 clk = ~clk;

    ng_ym2610 dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr ( wr ), .i_a ( a ), .i_dat ( wdat ), .o_dat ( rdat ), .o_irq_n ( irq_n ),
        .o_flags ( flags ), .o_tick_a ( tick_a ), .o_mode ( mode ),
        .o_ssg_tick ( ), .o_ssg ( ),
        .o_adpcma_tick ( ), .o_adpcma_l ( ), .o_adpcma_r ( ),
        .o_vrom_req ( ), .o_vrom_adr ( ), .i_vrom_ack ( 1'b0 ), .i_vrom_dat ( 8'h00 ),
        .o_vromb_req ( ), .o_vromb_adr ( ), .i_vromb_ack ( 1'b0 ), .i_vromb_dat ( 8'h00 ),
        .o_adpcma_late ( ), .o_adpcmb_late ( ),
        .o_adpcmb_tick ( ), .o_adpcmb_l ( ), .o_adpcmb_r ( ),
        .o_fm_tick ( ), .o_fm_l ( ), .o_fm_r ( ));

    //-----------------------------------------------------------------------------------
    // Clock enable, pulse count and flag events
    //-----------------------------------------------------------------------------------
    int     failures = 0;
    int     ph = 0;
    longint n_ce = 0;                           // i_ce pulses so far
    longint set_at [2][$];                      // i_ce count at each flag set, per timer
    logic [1:0] p_flags = 2'b00;
    string  phase = "ym_reset";

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_ym2610_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    always @(negedge clk) begin : CE_GEN
        ce = (ph == 0);
        ph = (ph == 2) ? 0 : ph + 1;
    end : CE_GEN

    // The i_ce count at each load (a write of $27 taking a load bit from 0 to 1).
    longint     load_at [2];
    logic [7:0] m_adr = 8'd0, m_mode = 8'd0;

    always @(posedge clk) begin : COUNT
        if (ce) n_ce++;
        if (!rst_n) begin
            m_adr = 8'd0; m_mode = 8'd0;
        end else if (wr && a == 2'd0) begin
            m_adr = wdat;
        end else if (wr && a == 2'd1 && m_adr == 8'h27) begin
            for (int t = 0; t < 2; t++) if (wdat[t] && !m_mode[t]) load_at[t] = n_ce;
            m_mode = wdat;
        end
    end : COUNT

    always @(negedge clk) begin : WATCH
        #2;
        for (int t = 0; t < 2; t++)
            if (flags[t] && !p_flags[t]) set_at[t].push_back(n_ce);
        p_flags = flags;
        check(irq_n == (flags == 2'b00), "ym_status", $sformatf("/IRQ %0d with flags %b", irq_n, flags));
    end : WATCH

    //-----------------------------------------------------------------------------------
    // Bus tasks: present at a negedge, pulse one clock
    //-----------------------------------------------------------------------------------
    task automatic port_wr(input logic [1:0] port, input logic [7:0] d);
        @(negedge clk) #5;
        a = port; wdat = d; wr = 1'b1;
        @(negedge clk) #5;
        wr = 1'b0;
    endtask

    task automatic reg_wr(input logic [7:0] r, input logic [7:0] d);
        port_wr(2'd0, r);
        port_wr(2'd1, d);
    endtask

    // Read a port: the result is in rv.
    logic [7:0] rv;
    task automatic rd(input logic [1:0] port);
        a = port;
        #1;
        rv = rdat;
    endtask

    task automatic wait_ce(input longint n);
        longint t_end;
        t_end = n_ce + n;
        while (n_ce < t_end) @(posedge clk);
    endtask

    task automatic clear_events;
        set_at[0].delete(); set_at[1].delete();
    endtask

    // The flag of timer t is reset each time it is seen, so every overflow sets it anew.
    task automatic run_and_reset(input int t, input logic [7:0] m, input longint ce_total);
        longint t_end;
        t_end = n_ce + ce_total;
        while (n_ce < t_end) begin
            @(negedge clk);
            if (flags[t]) reg_wr(8'h27, m | (t == 0 ? 8'h10 : 8'h20));
        end
    endtask

    // Check the flag events of timer t: the first within one count of the load, the
    // rest exactly one period apart. start: the i_ce count at the load.
    task automatic check_periods(input int t, input longint start, input longint period,
                                 input int want, input string name);
        longint unit_ce;
        unit_ce = (t == 0) ? TA_CE : TB_CE;
        check(set_at[t].size() >= want, name, $sformatf("timer %s: %0d flags, want %0d",
              t ? "B" : "A", set_at[t].size(), want));
        if (set_at[t].size() == 0) return;
        check(set_at[t][0] - start <= period && set_at[t][0] - start > period - unit_ce, name,
              $sformatf("timer %s: first flag %0d pulses after the load, period %0d",
                        t ? "B" : "A", set_at[t][0] - start, period));
        for (int i = 1; i < set_at[t].size(); i++)
            check(set_at[t][i] - set_at[t][i-1] == period, name,
                  $sformatf("timer %s: period %0d, want %0d", t ? "B" : "A",
                            set_at[t][i] - set_at[t][i-1], period));
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        logic [7:0] v [256];
        longint     start, per;
        int         na [4] = '{1023, 1000, 513, 0};
        int         nb [3] = '{255, 254, 250};
        void'($urandom(32'h4E47_0003));
        repeat (6) @(negedge clk);
        rst_n = 1'b1;
        repeat (3) @(negedge clk);
        rd(0); check(rv == 8'h00 && irq_n && flags == 2'b00, "ym_reset", "status after reset");
        port_wr(2'd0, 8'h03);
        rd(1); check(rv == 8'h00, "ym_reset", "SSG read-back after reset");
        $display("[ng_ym2610_tb] check ym_reset done");

        // ym_regs (the timer registers last, with timers left stopped)
        phase = "ym_regs";
        for (int r = 0; r < 256; r++) v[r] = 8'(urand());
        v[8'h27] = 8'h00;
        for (int r = 0; r < 256; r++) reg_wr(8'(r), v[r]);
        for (int r = 0; r < 256; r++) begin
            port_wr(2'd0, 8'(r));
            rd(1);
            check(rv == ((r < 16) ? v[r] : 8'h00), "ym_regs",
                  $sformatf("port A $%02h reads %h", r, rv));
        end
        port_wr(2'd2, 8'h05);                    // port B $05 ...
        port_wr(2'd3, 8'hC3);
        port_wr(2'd0, 8'h05);                    // ... leaves port A $05 alone
        rd(1); check(rv == v[5], "ym_regs", "a port B write reached port A");
        port_wr(2'd2, 8'h0A);                    // port B address does not move port A's
        rd(1); check(rv == v[5], "ym_regs", "port B address moved port A's");
        rd(2); check(rv == 8'h00, "ym_status", "port 2");
        rd(3); check(rv == 8'h00, "ym_status", "port 3");
        $display("[ng_ym2610_tb] check ym_regs: 256 registers");

        // ym_timer_a
        phase = "ym_timer_a";
        foreach (na[i]) begin
            reg_wr(8'h24, 8'(na[i] >> 2));
            reg_wr(8'h25, 8'(na[i] & 3));
            clear_events();
            per = (1024 - na[i]) * TA_CE;
            reg_wr(8'h27, 8'h05);                // enable A, load A
            run_and_reset(0, 8'h05, 4 * per + 10);
            check_periods(0, load_at[0], per, 4, "ym_timer_a");
            reg_wr(8'h27, 8'h30);                // stop, clear flags
            rd(0); check(rv == 8'h00, "ym_flag_reset", "flags not cleared");
            $display("[ng_ym2610_tb] check ym_timer_a: N = %0d, period %0d pulses, %0d flags",
                     na[i], per, set_at[0].size());
        end

        // ym_timer_b
        phase = "ym_timer_b";
        foreach (nb[i]) begin
            reg_wr(8'h26, 8'(nb[i]));
            clear_events();
            per = (256 - nb[i]) * TB_CE;
            reg_wr(8'h27, 8'h0A);                // enable B, load B
            run_and_reset(1, 8'h0A, 3 * per + 10);
            check_periods(1, load_at[1], per, 3, "ym_timer_b");
            reg_wr(8'h27, 8'h30);
            $display("[ng_ym2610_tb] check ym_timer_b: N = %0d, period %0d pulses, %0d flags",
                     nb[i], per, set_at[1].size());
        end

        // ym_enable: N A = 1016 (8 counts); loaded without the enable for 3 periods.
        phase = "ym_enable";
        reg_wr(8'h24, 8'(1016 >> 2)); reg_wr(8'h25, 8'(1016 & 3));
        clear_events();
        per = 8 * TA_CE;
        reg_wr(8'h27, 8'h01);
        wait_ce(3 * per - TA_CE);
        check(set_at[0].size() == 0 && flags == 2'b00, "ym_enable", "a flag without the enable");
        reg_wr(8'h27, 8'h05);                    // enable, keep loaded: no restart
        while (set_at[0].size() == 0) @(negedge clk);
        start = load_at[0];
        check((set_at[0][0] - start) % per == 0 || (set_at[0][0] - start) % per > per - TA_CE,
              "ym_enable", $sformatf("flag %0d pulses after the load, not in phase with period %0d",
                                     set_at[0][0] - start, per));
        check(set_at[0][0] - start > 2 * per, "ym_enable", "flag before the enable");
        $display("[ng_ym2610_tb] check ym_enable done");

        // ym_flag_reset: both timers flagged; reset B leaves A, and the reverse.
        phase = "ym_flag_reset";
        reg_wr(8'h26, 8'd255);
        reg_wr(8'h27, 8'h0F);                    // both loaded and enabled
        while (flags != 2'b11) @(negedge clk);
        reg_wr(8'h27, 8'h2F);                    // reset B
        check(flags == 2'b01, "ym_flag_reset", $sformatf("reset B left %b", flags));
        while (flags != 2'b11) @(negedge clk);   // still running: B sets again
        reg_wr(8'h27, 8'h1F);                    // reset A
        check(flags[0] == 1'b0 && flags[1] == 1'b1, "ym_flag_reset", $sformatf("reset A left %b", flags));
        reg_wr(8'h27, 8'h30);
        $display("[ng_ym2610_tb] check ym_flag_reset done");

        // ym_stop: load 0 stops timer A; a new load restarts it from N.
        phase = "ym_stop";
        reg_wr(8'h27, 8'h05);
        wait_ce(per / 2);
        reg_wr(8'h27, 8'h04);                    // load 0, enable kept
        clear_events();
        wait_ce(2 * per);
        check(set_at[0].size() == 0, "ym_stop", "a stopped timer flagged");
        clear_events();
        reg_wr(8'h27, 8'h05);
        run_and_reset(0, 8'h05, 2 * per + 10);
        check_periods(0, load_at[0], per, 2, "ym_stop");
        reg_wr(8'h27, 8'h30);
        $display("[ng_ym2610_tb] check ym_stop done");

        // ym_reload: N A 1016 running, then N A 1020: the period after the next overflow
        // is 4 counts.
        phase = "ym_reload";
        clear_events();
        reg_wr(8'h27, 8'h05);
        while (set_at[0].size() == 0) @(negedge clk);
        reg_wr(8'h27, 8'h15);
        reg_wr(8'h24, 8'(1020 >> 2)); reg_wr(8'h25, 8'(1020 & 3));
        run_and_reset(0, 8'h05, 3 * per);
        check(set_at[0].size() >= 3, "ym_reload", "too few flags");
        if (set_at[0].size() >= 3) begin
            check(set_at[0][1] - set_at[0][0] == per, "ym_reload",
                  $sformatf("the period running at the write changed: %0d", set_at[0][1] - set_at[0][0]));
            check(set_at[0][2] - set_at[0][1] == 4 * TA_CE, "ym_reload",
                  $sformatf("new period %0d, want %0d", set_at[0][2] - set_at[0][1], 4 * TA_CE));
        end
        reg_wr(8'h27, 8'h30);
        $display("[ng_ym2610_tb] check ym_reload done");

        // ym_both: A at 8 counts, B at 1 count (16 A counts), together.
        phase = "ym_both";
        reg_wr(8'h24, 8'(1016 >> 2)); reg_wr(8'h25, 8'(1016 & 3));
        reg_wr(8'h26, 8'd255);
        clear_events();
        reg_wr(8'h27, 8'h0F);
        begin
            longint t_end;
            t_end = n_ce + 4 * TB_CE + 10;
            while (n_ce < t_end) begin
                @(negedge clk);
                if (flags != 2'b00) reg_wr(8'h27, 8'h3F);
            end
        end
        check_periods(0, load_at[0], 8 * TA_CE, 8, "ym_both");
        check_periods(1, load_at[1], TB_CE, 4, "ym_both");
        $display("[ng_ym2610_tb] check ym_both: %0d A flags, %0d B flags", set_at[0].size(),
                 set_at[1].size());

        if (failures != 0) $fatal(1, "[ng_ym2610_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_ym2610_tb] PASS: ym_reset, ym_regs, ym_status, ym_timer_a, ym_timer_b, ym_enable, ym_flag_reset, ym_stop, ym_reload, ym_both");
        $finish;
    end : RUN

endmodule : ng_ym2610_tb
`default_nettype wire
