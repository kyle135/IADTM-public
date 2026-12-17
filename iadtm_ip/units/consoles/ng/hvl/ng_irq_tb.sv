// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_irq. Every clock, the pending flags and /IPL are
//  compared with a reference model: a flag is set by its source pulse (or by reset for
//  level 3) and cleared by a REG_IRQACK write with its data bit, a pulse winning over
//  an acknowledge in the same clock; /IPL is the highest pending level, one clock
//  later. Named checks:
//    irq_reset      level 3 pending and /IPL = 3 out of reset; again after a reset
//                   mid-run
//    irq_level      each source alone raises its level, which stays until acknowledged
//    irq_priority   every combination of pending levels gives the highest on /IPL
//    irq_ack        each acknowledge bit clears only its level, all 8 data values
//    irq_ack_decode only a write to LSPC offset 6 acknowledges: other offsets, reads,
//                   and writes without the LSPC select do nothing
//    irq_race       a pulse in the clock of its own acknowledge leaves the flag set
//    irq_random     20,000 clocks of random pulses and bus writes
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_irq_tb;

    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       vblank = 1'b0, timer = 1'b0;
    logic       lspc_sel = 1'b0, wr = 1'b0;
    logic [2:0] adr = 3'd0, dat = 3'd0;
    logic [2:0] ipl_n;
    logic [3:1] pending;

    always #20.69 clk = ~clk;

    ng_irq dut (
        .i_clk      ( clk      ), .i_rst_n ( rst_n ),
        .i_vblank   ( vblank   ), .i_timer ( timer ),
        .i_lspc_sel ( lspc_sel ), .i_wr    ( wr    ), .i_adr ( adr ), .i_dat ( dat ),
        .o_ipl_n    ( ipl_n    ), .o_pending ( pending )
    );

    //-----------------------------------------------------------------------------------
    // Reference model, advanced at each posedge from the inputs held since the negedge
    //-----------------------------------------------------------------------------------
    int       failures = 0;
    bit [3:1] m_pend = 3'b100;
    int       m_level = 3;
    string    phase = "irq_reset";
    bit       seen_level [4];

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_irq_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    function automatic int highest(input bit [3:1] p);
        return p[3] ? 3 : (p[2] ? 2 : (p[1] ? 1 : 0));
    endfunction

    always @(posedge clk) begin : MODEL
        bit [3:1] ack;
        if (!rst_n) begin
            m_pend = 3'b100;
            m_level = 3;
        end else begin
            ack = '0;
            if (lspc_sel && wr && adr == 3'd6) ack = {dat[0], dat[1], dat[2]};
            m_pend = (m_pend & ~ack) | {1'b0, timer, vblank};
            m_level = highest(m_pend);
        end
    end : MODEL

    always @(negedge clk) begin : COMPARE
        check(pending == m_pend, phase, $sformatf("pending %b, want %b", pending, m_pend));
        check(ipl_n == ~3'(m_level), phase,
              $sformatf("/IPL %b, want level %0d", ipl_n, m_level));
        if (rst_n) seen_level[m_level] = 1;
    end : COMPARE

    // One clock of inputs, presented after the negedge compare.
    task automatic step(input bit v, input bit t, input bit s, input bit w,
                        input logic [2:0] a, input logic [2:0] d);
        @(negedge clk);
        #1;
        vblank = v; timer = t; lspc_sel = s; wr = w; adr = a; dat = d;
    endtask

    task automatic idle(input int n);
        repeat (n) step(0, 0, 0, 0, 3'd0, 3'd0);
    endtask

    task automatic ack(input logic [2:0] d);
        step(0, 0, 1, 1, 3'd6, d);
        idle(1);
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        void'($urandom(32'h4E47_0001));
        repeat (4) @(negedge clk);
        #1 rst_n = 1'b1;
        idle(4);
        check(pending == 3'b100 && ipl_n == ~3'd3, "irq_reset", "level 3 not pending");
        $display("[ng_irq_tb] check irq_reset: level 3 pending from reset");

        phase = "irq_level";
        ack(3'b001);
        check(pending == 3'b000 && ipl_n == 3'b111, "irq_level", "level 3 not cleared");
        step(1, 0, 0, 0, 3'd0, 3'd0); idle(20);
        check(pending == 3'b001 && ipl_n == ~3'd1, "irq_level", "V-blank not held");
        ack(3'b100);
        step(0, 1, 0, 0, 3'd0, 3'd0); idle(20);
        check(pending == 3'b010 && ipl_n == ~3'd2, "irq_level", "timer not held");
        ack(3'b010);
        check(pending == 3'b000, "irq_level", "timer not cleared");
        $display("[ng_irq_tb] check irq_level done");

        phase = "irq_priority";
        for (int p = 0; p < 4; p++) begin           // levels 1 and 2; level 3 via reset
            step(p[0], p[1], 0, 0, 3'd0, 3'd0); idle(2);
            check(ipl_n == ~3'(highest({1'b0, p[1], p[0]})), "irq_priority",
                  $sformatf("levels %b", p[1:0]));
            ack(3'b111);
        end
        for (int p = 0; p < 4; p++) begin
            @(negedge clk) #1 rst_n = 1'b0;
            idle(1);
            #1 rst_n = 1'b1;
            step(p[0], p[1], 0, 0, 3'd0, 3'd0); idle(2);
            check(ipl_n == ~3'd3, "irq_priority", $sformatf("level 3 with levels %b", p[1:0]));
            ack(3'b001);
            check(ipl_n == ~3'(highest({1'b0, p[1], p[0]})), "irq_priority",
                  $sformatf("after level 3, levels %b", p[1:0]));
            ack(3'b111);
        end
        $display("[ng_irq_tb] check irq_priority done");

        phase = "irq_ack";
        for (int d = 0; d < 8; d++) begin
            @(negedge clk) #1 rst_n = 1'b0;
            idle(1);
            #1 rst_n = 1'b1;
            step(1, 1, 0, 0, 3'd0, 3'd0); idle(1);
            ack(3'(d));                               // the model checks each bit
        end
        $display("[ng_irq_tb] check irq_ack: all 8 data values");

        phase = "irq_ack_decode";
        step(1, 1, 0, 0, 3'd0, 3'd0); idle(1);
        for (int a = 0; a < 8; a++) if (a != 6) begin
            step(0, 0, 1, 1, 3'(a), 3'b111); idle(1);
        end
        step(0, 0, 1, 0, 3'd6, 3'b111); idle(1);      // a read of $3C000C
        step(0, 0, 0, 1, 3'd6, 3'b111); idle(1);      // a write elsewhere
        check(pending == 3'b011, "irq_ack_decode", "a flag cleared without REG_IRQACK");
        ack(3'b111);
        $display("[ng_irq_tb] check irq_ack_decode done");

        phase = "irq_race";
        step(1, 1, 0, 0, 3'd0, 3'd0);
        step(1, 0, 1, 1, 3'd6, 3'b111);              // V-blank again with its acknowledge
        idle(1);
        check(pending == 3'b001, "irq_race", "the pulse lost to the acknowledge");
        step(0, 1, 1, 1, 3'd6, 3'b110);              // timer again with its acknowledge
        idle(1);
        check(pending == 3'b010, "irq_race", "timer lost to the acknowledge");
        ack(3'b111);
        $display("[ng_irq_tb] check irq_race done");

        phase = "irq_random";
        for (int k = 0; k < 20000; k++)
            step($urandom_range(0, 15) == 0, $urandom_range(0, 15) == 0,
                 $urandom_range(0, 3) != 0, $urandom_range(0, 3) == 0,
                 ($urandom_range(0, 1) == 0) ? 3'd6 : 3'(urand()), 3'(urand()));
        idle(2);
        check(seen_level[0] && seen_level[1] && seen_level[2] && seen_level[3], "irq_random",
              "not every level was seen");
        $display("[ng_irq_tb] check irq_random: 20000 clocks");

        if (failures != 0) $fatal(1, "[ng_irq_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_irq_tb] PASS: irq_reset, irq_level, irq_priority, irq_ack, irq_ack_decode, irq_race, irq_random");
        $finish;
    end : RUN

endmodule : ng_irq_tb
`default_nettype wire
