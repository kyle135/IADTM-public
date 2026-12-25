//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Author:      Kyle D. Gilsdorf
// File:        uart_timing_generator_tb.sv
// Module:      uart_timing_generator_tb
// Description: Directed, self-checking testbench for uart_timing_generator.
//
//              Six generators run side by side at different CLK_FREQ values
//              on one clock and one baud_rate/oversampling_mode. A monitor per
//              generator counts rising edges of rx_clk on clk, as
//              uart_transmitter and uart_receiver do, and times one 10-bit
//              frame's worth of ticks.
//
//              T01  Ten baud rates x 16x/13x: every tick period is
//                   CLK_FREQ / (oversample x baud) rounded down or up, and ten
//                   bits take 10 x CLK_FREQ / baud clocks within one clock
//                   (BUG-017: the old generator ran up to 8.5 % fast). A rate
//                   above one toggle per clock gives a tick every two clocks.
//                   Four rates need more than 16 bits of baud_rate (FEAT-037);
//                   at 2^27 baud the 16x step is 2^32, which a 32-bit step
//                   would wrap to 0.
//              T02  baud_rate 0 stops the clocks; a real rate restarts them.
//              T03  tx_clk equals rx_clk, and clk_en is high exactly in the
//                   clock after each of their edges, throughout.
//
//              Runs under Verilator (`make verilator_all`). Pass +vcd for a
//              waveform; it is off by default because the run is millions of
//              clocks long.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module uart_timing_generator_tb;

    localparam int NGEN  = 6;
    localparam int NBITS = 10;                // Bits timed per case: one 8N1 frame
    localparam int NBAUD = 10;
    // 1 MHz makes the fast rates hit the limit; the GX150 runs its UART from
    // 20 MHz, the GX75, RZRD and SFYDOSH boards from 25 MHz, and the ML505 from
    // 100 MHz (the module default); 50 MHz is a common board oscillator.
    // Ascending, so the last one needs the most clocks per case. 65535 was the
    // fastest rate while baud_rate was 16 bits.
    localparam int FREQ  [NGEN]  = '{1_000_000, 20_000_000, 25_000_000, 50_000_000, 100_000_000, 100_000_000};
    localparam bit PIPE  [NGEN]  = '{0, 0, 0, 0, 0, 1};      // RATE_PIPE, as asic_top has it
    localparam int BAUDS [NBAUD] = '{1200, 9600, 19200, 38400, 57600, 65535,
                                     115_200, 921_600, 3_000_000, 134_217_728};

    //-----------------------------------------------------------------------------------
    // Stimulus and monitor nets
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n;
    logic [31:0] baud_rate;
    logic        oversampling_mode;
    logic        arm;                         // Monitors time the next span ticks
    int          span;                        // Tick periods to time: oversample x NBITS
    longint      cycle = 0;                   // Clock count

    wire  [NGEN-1:0]   rx_clk_v;              // Per generator
    wire  [NGEN-1:0]   done_v;                //   span ticks timed since arm
    wire  [NGEN-1:0]   bad_v;                 //   tx_clk/rx_clk/clk_en ever inconsistent
    wire signed [63:0] elapsed_w [NGEN];      //   clocks from the first timed tick to the last
    wire signed [31:0] pmin_w    [NGEN];      //   shortest tick period
    wire signed [31:0] pmax_w    [NGEN];      //   longest tick period

    int          pass_count = 0;
    int          fail_count = 0;

    always #5 clk = ~clk;

    always @(posedge clk)
        cycle <= cycle + 1;

    //-----------------------------------------------------------------------------------
    // Generators and their monitors
    //-----------------------------------------------------------------------------------
    for (genvar g = 0; g < NGEN; g++) begin : gen
        wire    tx_clk;
        wire    rx_clk;
        wire    clk_en;
        logic   rx_q    = 1'b0;               // rx_clk one clock earlier
        logic   done    = 1'b0;
        int     n_ticks = 0;
        int     n_bad   = 0;
        int     p_min   = 0;
        int     p_max   = 0;
        longint t_first = 0;
        longint t_prev  = 0;
        longint t_last  = 0;

        uart_timing_generator #(
            .CLK_FREQ          ( FREQ[g]           ),
            .RATE_PIPE         ( PIPE[g]           ))
        dut (
            .clk               ( clk               ),
            .rst_n             ( rst_n             ),
            .baud_rate         ( baud_rate         ),
            .oversampling_mode ( oversampling_mode ),
            .tx_clk            ( tx_clk            ),
            .rx_clk            ( rx_clk            ),
            .clk_en            ( clk_en            ));

        initial forever begin
            @(posedge clk);
            if (rst_n) begin
                if ((tx_clk !== rx_clk) || (clk_en !== (rx_clk ^ rx_q)))
                    n_bad++;
                if (!arm) begin
                    done    = 1'b0;
                    n_ticks = 0;
                end
                else if (rx_clk && !rx_q && !done) begin
                    if (n_ticks == 0) begin
                        t_first = cycle;
                        p_min   = 32'h7FFF_FFFF;
                        p_max   = 0;
                    end
                    else begin
                        if (int'(cycle - t_prev) < p_min) p_min = int'(cycle - t_prev);
                        if (int'(cycle - t_prev) > p_max) p_max = int'(cycle - t_prev);
                    end
                    t_prev = cycle;
                    if (n_ticks == span) begin
                        t_last = cycle;
                        done   = 1'b1;
                    end
                    n_ticks++;
                end
            end
            rx_q = rx_clk;
        end

        assign rx_clk_v[g]  = rx_clk;
        assign done_v[g]    = done;
        assign bad_v[g]     = (n_bad != 0);
        assign elapsed_w[g] = t_last - t_first;
        assign pmin_w[g]    = p_min;
        assign pmax_w[g]    = p_max;
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input bit cond);
        if (cond) pass_count++;
        else begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    // Check generator g's timed span against the rate asked for; return its error.
    task automatic check_rate(input int g, input int baud, input int osr, output string err);
        longint freq, bps, rate, diff;
        string  tag;
        freq = longint'(FREQ[g]);
        bps  = longint'(baud);
        rate = bps * osr;                                  // Ticks per second asked for
        tag  = $sformatf("%0d MHz, %0d baud, %0dx", FREQ[g] / 1_000_000, baud, osr);
        if (2 * rate > freq) begin
            check({tag, ": limited to a tick every 2 clocks"}, (pmin_w[g] == 2) && (pmax_w[g] == 2));
            err = "  limit";
        end
        else begin
            // |period - freq / rate| < 1 for the shortest and the longest period
            check({tag, ": tick period rounds the ideal one"},
                  (pmin_w[g] * rate > freq - rate) && (pmax_w[g] * rate < freq + rate));
            // |elapsed - NBITS x freq / baud| < 1
            diff = elapsed_w[g] * bps - NBITS * freq;
            check({tag, ": ten bits within one clock"}, (diff < bps) && (diff > -bps));
            if ((diff >= bps) || (diff <= -bps) || (pmax_w[g] - pmin_w[g] > 1))
                $display("       %s: %0d clocks for %0d bits (ideal %0.2f), tick %0d..%0d clocks",
                         tag, elapsed_w[g], NBITS, real'(NBITS * freq) / real'(baud),
                         pmin_w[g], pmax_w[g]);
            err = $sformatf("%7.3f", 100.0 * (real'(NBITS * freq) / real'(baud * elapsed_w[g]) - 1.0));
        end
    endtask

    // Set a rate, time one frame's worth of ticks on every generator, check them.
    task automatic run_case(input int baud, input logic osr13);
        int    osr, limit;
        string row, err;
        osr = osr13 ? 13 : 16;
        @(negedge clk);
        arm               = 1'b0;
        baud_rate         = 32'(baud);
        oversampling_mode = osr13;
        span              = osr * NBITS;
        repeat (4) @(negedge clk);                // the new step registers one or two clocks later
        arm   = 1'b1;
        // A rate at the limit still takes two clocks per tick.
        limit = (2 * (FREQ[NGEN-1] / baud) + 2 * osr) * (NBITS + 1) + 100;
        fork
            wait (&done_v);
            repeat (limit) @(negedge clk);
        join_any
        disable fork;
        @(negedge clk);                           // let the monitors' outputs settle
        check($sformatf("%0d baud, %0dx: every generator ticked %0d times", baud, osr, span + 1),
              &done_v);
        row = $sformatf("%9d baud %0dx  rate error %%:", baud, osr);
        for (int g = 0; g < NGEN; g++) begin
            if (done_v[g]) check_rate(g, baud, osr, err);
            else           err = "   none";
            row = {row, $sformatf("  %0d MHz %s", FREQ[g] / 1_000_000, err)};
        end
        $display("       %s", row);
        @(negedge clk);
        arm = 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        int             fails_before;
        logic [NGEN-1:0] snap;
        bit             stopped;

        if ($test$plusargs("vcd")) begin
            $dumpfile("uart_timing_generator_tb.vcd");
            $dumpvars(0, uart_timing_generator_tb);
        end

        rst_n             = 1'b0;
        baud_rate         = 32'd9600;
        oversampling_mode = 1'b0;
        arm               = 1'b0;
        span              = 0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // --- T01: rate accuracy -----------------------------------------------------
        fails_before = fail_count;
        for (int o = 0; o < 2; o++)
            for (int b = 0; b < NBAUD; b++)
                run_case(BAUDS[b], o[0]);
        $display("[%s] T01 rate accuracy (%0d baud rates x 16x/13x x %0d clocks)",
                 (fail_count == fails_before) ? "PASS" : "FAIL", NBAUD, NGEN);

        // --- T02: baud_rate 0 -------------------------------------------------------
        fails_before = fail_count;
        @(negedge clk);
        baud_rate = 32'd0;
        repeat (4) @(negedge clk);
        snap    = rx_clk_v;
        stopped = 1'b1;
        repeat (20_000) begin
            @(negedge clk);
            if (rx_clk_v !== snap) stopped = 1'b0;
        end
        check("T02 baud_rate 0 stops the clocks", stopped);
        run_case(9600, 1'b0);
        $display("[%s] T02 baud_rate 0 stops the clocks, 9600 restarts them",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        // --- T03: tx_clk, rx_clk and clk_en agree -----------------------------------
        fails_before = fail_count;
        for (int g = 0; g < NGEN; g++)
            check($sformatf("T03 %0d MHz: tx_clk == rx_clk, clk_en after each edge",
                            FREQ[g] / 1_000_000), !bad_v[g]);
        $display("[%s] T03 tx_clk, rx_clk and clk_en agree",
                 (fail_count == fails_before) ? "PASS" : "FAIL");

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[uart_timing_generator_tb] SIMULATION PASS");
        if (fail_count != 0) $fatal(1, "uart_timing_generator_tb: %0d checks failed", fail_count);
        $finish;
    end

endmodule : uart_timing_generator_tb
`default_nettype wire
