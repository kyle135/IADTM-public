//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mic_level_demo_tb.sv
//  Module:      mic_level_demo_tb
//  Description:
//      Direct (non-UVM) self-checking bench for mic_level_demo and i2s_mic_rx. A
//      behavioural model of the MSM261S4030H0R (L/R low, so left channel) watches SCK
//      and WS like the real mic: it samples WS on SCK rising edges, starts a word one
//      SCK after a WS change, drives SD 15 ns after each SCK falling edge, and leaves
//      SD at 0 (the module's 100K pull-down) outside its 24 bits. Every word the model
//      sends is queued and compared bit-exact with each i2s_mic_rx sample.
//      Checks: SCK = 16 clocks, WS = 64 SCK, low WS = left; silence keeps the LED bar
//      dark, and so does the 2^20 DC offset alone; a sine of amplitude 196608 on that
//      offset gives LED bar 0x7F once the DC filter settles; the peak hold lands
//      within 5% of the amplitude, is shown on the display with SW0 up, and is cleared
//      by BTN0; random and full-scale words arrive intact. The DUT's time constants
//      are shortened for simulation.
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mic_level_demo_tb;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer CLK_DIV     = 16;
    localparam integer FRAME_CLKS  = 64 * CLK_DIV;      // i_clk cycles per I2S frame
    localparam integer SINE_AMP    = 196608;            // Between 2^17 and 2^18
    localparam integer DC_OFFSET   = 1 << 20;
    localparam integer SINE_PERIOD = 32;                // Samples per sine period
    localparam integer QDEPTH      = 4096;              // Expected-word ring size

    // Model source selection
    localparam integer SRC_ZERO    = 0;
    localparam integer SRC_SINE    = 1;
    localparam integer SRC_RANDOM  = 2;
    localparam integer SRC_DC      = 3;                 // DC offset only (quiet room)

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    logic       clk  = 1'b0;
    logic       btn3 = 1'b0;
    logic       btn0 = 1'b0;
    logic       sw0  = 1'b0;
    logic       mic_sd_drive;                   // Model drives SD this bit
    logic       mic_sd_bit;                     // Bit the model drives
    wire        mic_sck;
    wire        mic_ws;
    wire        mic_sd;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire        dp;
    wire  [3:0] an;

    // Pull-down resolved in the bench: SD reads 0 whenever the mic tristates it.
    assign mic_sd = mic_sd_drive ? mic_sd_bit : 1'b0;

    always #10 clk = ~clk;                      // 50 MHz

    mic_level_demo
    #(
        .CLK_DIV     ( CLK_DIV ),
        .DC_SHIFT    ( 6       ),               // tau = 64 samples
        .DECAY_SHIFT ( 8       ),               // tau = 256 samples
        .HOLD_BITS   ( 12      )                // display update every 4096 clocks
    )
    u_dut (
        .i_clk     ( clk     ),
        .i_btn3    ( btn3    ),
        .i_btn0    ( btn0    ),
        .i_sw0     ( sw0     ),
        .o_mic_sck ( mic_sck ),
        .o_mic_ws  ( mic_ws  ),
        .i_mic_sd  ( mic_sd  ),
        .o_led     ( led     ),
        .o_seg     ( seg     ),
        .o_dp      ( dp      ),
        .o_an      ( an      )
    );

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    integer errors   = 0;
    integer checked  = 0;
    integer sent     = 0;
    integer q_wr     = 0;
    integer q_rd     = 0;
    integer src      = SRC_ZERO;
    integer sine_idx = 0;
    integer seed     = 32'h5EED_A11C;
    logic [23:0] expected_q [0:QDEPTH-1];
    logic [23:0] forced_q   [0:7];              // Words sent before src takes over
    integer forced_n = 0;
    integer forced_i = 0;

    task automatic fail(input string msg);
        errors++;
        $display("[mic_level_demo_tb][FAIL] t=%0t %s", $time, msg);
    endtask

    function automatic logic [23:0] next_word();
        real    v_angle;
        integer v_val;
        if (forced_i < forced_n) begin
            next_word = forced_q[forced_i];
            forced_i++;
        end
        else begin
            case (src)
                SRC_SINE: begin
                    v_angle  = 2.0 * 3.14159265358979 * sine_idx / SINE_PERIOD;
                    v_val    = DC_OFFSET + $rtoi(SINE_AMP * $sin(v_angle));
                    sine_idx = (sine_idx + 1) % SINE_PERIOD;
                    next_word = v_val[23:0];
                end
                SRC_RANDOM: next_word = 24'($urandom(seed));
                SRC_DC:     next_word = 24'(DC_OFFSET);
                default:    next_word = 24'd0;
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // MSM261S4030H0R model (L/R = 0: drives the left half-frame)
    //-----------------------------------------------------------------------------------
    logic        m_ws_last = 1'b1;
    logic        m_half    = 1'b1;
    integer      m_bit     = 99;
    logic [23:0] m_word    = '0;

    initial begin
        mic_sd_drive = 1'b0;
        mic_sd_bit   = 1'b0;
    end

    always @(posedge mic_sck) begin
        if (mic_ws !== m_ws_last) begin
            m_half = mic_ws;
            m_bit  = 0;
            if (mic_ws == 1'b0) begin
                m_word = next_word();
                expected_q[q_wr % QDEPTH] = m_word;
                q_wr++;
                sent++;
            end
        end
        else
            m_bit++;
        m_ws_last = mic_ws;
    end

    always @(negedge mic_sck) begin
        #15;
        if (m_half == 1'b0 && m_bit < 24) begin
            mic_sd_drive = 1'b1;
            mic_sd_bit   = m_word[23 - m_bit];
        end
        else
            mic_sd_drive = 1'b0;
    end

    //-----------------------------------------------------------------------------------
    // Scoreboard: every received sample must match the next word the model sent
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin
        if (u_dut.w_sample_valid) begin
            if (q_rd >= q_wr)
                fail("sample received with no word sent");
            else begin
                if (u_dut.w_sample !== expected_q[q_rd % QDEPTH])
                    fail($sformatf("sample %0d: got %06h, sent %06h", q_rd,
                                   u_dut.w_sample, expected_q[q_rd % QDEPTH]));
                q_rd++;
                checked++;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic wait_frames(input integer n);
        repeat (n * FRAME_CLKS) @(posedge clk);
    endtask

    task automatic reset_dut();
        btn3 = 1'b1;
        repeat (10) @(posedge clk);
        btn3 = 1'b0;
        repeat (40) @(posedge clk);
        // Words sent before the reset never complete; drop them from the scoreboard.
        @(negedge clk);
        q_rd = q_wr;
    endtask

    task automatic check_timing();
        realtime t0, t1, w0, w1;
        @(posedge mic_sck) t0 = $realtime;
        @(posedge mic_sck) t1 = $realtime;
        if (t1 - t0 != CLK_DIV * 20.0)
            fail($sformatf("SCK period %0.1f ns, expected %0d", t1 - t0, CLK_DIV * 20));
        @(negedge mic_ws) w0 = $realtime;
        @(negedge mic_ws) w1 = $realtime;
        if (w1 - w0 != FRAME_CLKS * 20.0)
            fail($sformatf("WS period %0.1f ns, expected %0d", w1 - w0, FRAME_CLKS * 20));
        if (!(w1 - w0 > 0))
            fail("WS never toggled");
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    integer i;
    integer peak;
    integer led_bad;

    initial begin
        $display("[mic_level_demo_tb] start");

        // 1. Reset, clock timing, silence.
        src = SRC_ZERO;
        reset_dut();
        check_timing();
        led_bad = 0;
        for (i = 0; i < 100; i++) begin
            wait_frames(1);
            if (led !== 8'h00) led_bad++;
        end
        if (led_bad != 0)
            fail($sformatf("LED bar lit during silence in %0d of 100 frames", led_bad));
        if (checked == 0)
            fail("no samples received during silence");

        // 2. Sine on a large DC offset: let the DC filter settle, then clear the peak.
        reset_dut();
        sine_idx = 0;
        src      = SRC_SINE;
        wait_frames(1000);                      // > 15 DC time constants
        btn0 = 1'b1;
        repeat (8) @(posedge clk);
        btn0 = 1'b0;
        led_bad = 0;
        for (i = 0; i < 200; i++) begin
            wait_frames(1);
            if (led !== 8'h7F) led_bad++;
        end
        if (led_bad != 0)
            fail($sformatf("LED bar not 7F in %0d of 200 frames (last %02h)",
                           led_bad, led));
        peak = int'(u_dut.r_peak);
        if (peak < SINE_AMP * 95 / 100 || peak > SINE_AMP * 105 / 100)
            fail($sformatf("peak hold %0d outside 5%% of %0d", peak, SINE_AMP));
        else
            $display("[mic_level_demo_tb] sine: LED bar 7F, peak %0d (amplitude %0d)",
                     peak, SINE_AMP);

        // 3. Display shows the peak hold with SW0 up (DP lit on the rightmost digit).
        sw0 = 1'b1;
        repeat (3 * 4096) @(posedge clk);
        if (u_dut.r_disp_value !== u_dut.r_peak[23:8] || u_dut.r_disp_peak !== 1'b1)
            fail($sformatf("display %04h, expected peak %04h", u_dut.r_disp_value,
                           u_dut.r_peak[23:8]));
        @(negedge an[0]);
        @(posedge clk); @(posedge clk);
        if (dp !== 1'b0) fail("DP not lit on digit 0 in peak mode");

        // 4. The sound stops but the DC offset stays: the bar goes dark, and BTN0
        //    clears the peak hold.
        src = SRC_DC;
        wait_frames(1500);
        btn0 = 1'b1;
        repeat (8) @(posedge clk);
        btn0 = 1'b0;
        wait_frames(2);
        if (u_dut.r_peak > 24'd64)
            fail($sformatf("peak hold %0d after clear in silence", u_dut.r_peak));
        if (led !== 8'h00)
            fail($sformatf("LED bar %02h after the sound stopped", led));

        // 5. Full-scale and random words arrive bit-exact.
        forced_q[0] = 24'h800000;
        forced_q[1] = 24'h7FFFFF;
        forced_q[2] = 24'hFFFFFF;
        forced_q[3] = 24'h000001;
        forced_q[4] = 24'hA5A5A5;
        forced_q[5] = 24'h5A5A5A;
        forced_i    = 0;
        forced_n    = 6;
        src         = SRC_RANDOM;
        wait_frames(300);

        if (checked < 2000)
            fail($sformatf("only %0d samples checked", checked));
        if (errors == 0)
            $display("[mic_level_demo_tb] SIMULATION PASS - %0d samples exact, %0d sent",
                     checked, sent);
        else
            $display("[mic_level_demo_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

    // Watchdog
    initial begin
        #200ms;
        $display("[mic_level_demo_tb] SIMULATION FAIL - watchdog timeout");
        $finish;
    end

endmodule : mic_level_demo_tb
`default_nettype wire
