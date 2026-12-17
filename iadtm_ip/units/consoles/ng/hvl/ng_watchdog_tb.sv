// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_watchdog, with a short period (PERIOD = 1000,
//  RST_CLOCKS = 32) and once at the default period. Every clock, o_rst_n and o_fired
//  are compared with a reference model: the reset starts PERIOD clocks after the last
//  kick (or after reset or the end of the last watchdog reset), lasts RST_CLOCKS
//  clocks, and o_fired pulses in its first clock. Named checks:
//    wdog_reset     no reset while kicked; o_rst_n follows the board reset
//    wdog_kick      kicks spaced PERIOD - 1 clocks apart, for 50 periods, never fire
//    wdog_period    an unkicked count fires exactly PERIOD clocks after the last kick
//    wdog_length    the reset lasts RST_CLOCKS, then counting restarts; kicks during
//                   the reset are ignored
//    wdog_repeat    with no kicks it fires every PERIOD + RST_CLOCKS clocks
//    wdog_default   the default PERIOD, 3,244,032 clocks, fires on time
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_watchdog_tb;

    localparam int PERIOD = 1000;
    localparam int RSTC   = 32;
    localparam int DEF_PERIOD = 8 * 264 * 384 * 4;  // Eight frames at master / 4

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic kick = 1'b0;
    logic sys_rst_n, fired;
    logic def_rst_n, def_fired;

    always #20.69 clk = ~clk;

    ng_watchdog #(.PERIOD(PERIOD), .RST_CLOCKS(RSTC)) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_kick ( kick ),
        .o_rst_n ( sys_rst_n ), .o_fired ( fired ));

    ng_watchdog dut_default (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_kick ( 1'b0 ),
        .o_rst_n ( def_rst_n ), .o_fired ( def_fired ));

    //-----------------------------------------------------------------------------------
    // Reference model: clocks since the last restart, and reset clocks left
    //-----------------------------------------------------------------------------------
    int    failures = 0;
    int    m_cnt = 0, m_rst = 0;
    bit    m_fired = 0;
    int    n_fired = 0, n_def_fired = 0;
    longint clk_no = 0, def_fire_clk = -1;
    longint rst_clk = 0;                        // Last posedge that saw the board reset
    string phase = "wdog_reset";

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_watchdog_tb] FAIL %s: %s (t=%0t)", name, msg,
                                        $time);
        end
    endtask

    always @(posedge clk) begin : MODEL
        clk_no++;
        if (!rst_n) rst_clk = clk_no;
        if (!rst_n) begin
            m_cnt = 0; m_rst = 0; m_fired = 0;
        end else begin
            m_fired = 0;
            if (m_rst > 0) begin
                m_rst--; m_cnt = 0;
            end else if (!kick && m_cnt == PERIOD - 1) begin
                m_rst = RSTC; m_cnt = 0; m_fired = 1;
            end else if (kick) begin
                m_cnt = 0;
            end else begin
                m_cnt++;
            end
        end
    end : MODEL

    always @(negedge clk) begin : COMPARE
        check(sys_rst_n == (rst_n && m_rst == 0), phase,
              $sformatf("o_rst_n %0d, model reset clocks left %0d", sys_rst_n, m_rst));
        check(fired == m_fired, phase, $sformatf("o_fired %0d, want %0d", fired, m_fired));
        if (fired) n_fired++;
        if (def_fired) begin n_def_fired++; def_fire_clk = clk_no; end
    end : COMPARE

    task automatic clocks(input int n);
        repeat (n) @(negedge clk);
    endtask

    task automatic pulse_kick;
        @(negedge clk) #1 kick = 1'b1;
        @(negedge clk) #1 kick = 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int n_before;
        clocks(4);
        check(!sys_rst_n && !def_rst_n, "wdog_reset", "o_rst_n high during the board reset");
        #1 rst_n = 1'b1;

        phase = "wdog_kick";
        for (int k = 0; k < 50; k++) begin
            clocks(PERIOD - 3);
            pulse_kick();
        end
        check(n_fired == 0, "wdog_kick", "fired while kicked");
        $display("[ng_watchdog_tb] check wdog_kick: 50 periods kicked, no reset");

        phase = "wdog_period";
        pulse_kick();
        clocks(PERIOD + 4);
        check(n_fired == 1, "wdog_period", $sformatf("%0d resets, want 1", n_fired));
        $display("[ng_watchdog_tb] check wdog_period: fired %0d clocks after the kick", PERIOD);

        phase = "wdog_length";
        clocks(10);
        for (int k = 0; k < 10; k++) begin       // the model ignores kicks in the reset too
            @(negedge clk) #1 kick = 1'b1;
        end
        @(negedge clk) #1 kick = 1'b0;
        clocks(PERIOD + RSTC);
        $display("[ng_watchdog_tb] check wdog_length: %0d-clock reset", RSTC);

        phase = "wdog_repeat";
        n_before = n_fired;
        clocks(5 * (PERIOD + RSTC));
        check(n_fired - n_before >= 4, "wdog_repeat", "did not repeat");
        $display("[ng_watchdog_tb] check wdog_repeat: %0d resets", n_fired - n_before);

        phase = "wdog_reset";
        @(negedge clk) #1 rst_n = 1'b0;
        clocks(3);
        #1 rst_n = 1'b1;
        clocks(PERIOD / 2);
        pulse_kick();
        $display("[ng_watchdog_tb] check wdog_reset done");

        // The default instance has not been kicked since the board reset above.
        phase = "wdog_default";
        while (n_def_fired == 0) @(negedge clk);
        $display("[ng_watchdog_tb] check wdog_default: fired after %0d clocks",
                 def_fire_clk - rst_clk);
        check(def_fire_clk - rst_clk == DEF_PERIOD, "wdog_default",
              $sformatf("fired %0d clocks after reset, want %0d", def_fire_clk - rst_clk,
                        DEF_PERIOD));
        clocks(40);
        check(def_rst_n, "wdog_default", "default reset not released");

        if (failures != 0) $fatal(1, "[ng_watchdog_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_watchdog_tb] PASS: wdog_reset, wdog_kick, wdog_period, wdog_length, wdog_repeat, wdog_default");
        $finish;
    end : RUN

endmodule : ng_watchdog_tb
`default_nettype wire
