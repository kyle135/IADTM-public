// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_dsp directed checks. Expected values are worked out here from the documented formulas:
// the rate table, BRR decode, the envelope steps, noise, volumes and echo.
module snes_dsp_tb;
    localparam int CLOCKS_PER_CE   = 20;                // 21.477 / 1.024 MHz, rounded down
    localparam int CE_PER_SAMPLE   = 32;
    localparam int MAX_BUSY_CLOCKS = 17;                // Leaves the last clocks to the CPU
    // A voice takes at most this many samples from KON to its first enveloped output
    localparam int KON_SAMPLES     = 8;
    localparam logic [15:0] DIR_ADR   = 16'h0200;       // Directory page $02
    localparam logic [15:0] BRR_ADR   = 16'h1000;
    localparam logic [15:0] ECHO_ADR  = 16'h8000;       // ESA $80
    localparam logic [7:0]  HDR_LOOP  = 8'h03;          // End and loop flags
    localparam logic [7:0]  HDR_END   = 8'h01;          // End flag only: silence
    localparam logic [7:0]  SHIFT_12  = 8'hC0;
    localparam int          TONE_L    = 1016;           // Voice 0 steady left, see play_tone
    localparam int          TONE_R    = 4000;           // Voice 0 steady right
    localparam int          TONE_AMP_L = 2032;          // Before the main volume

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic ce = 1'b0;
    logic [6:0] reg_adr = 7'd0;
    logic reg_wr = 1'b0;
    logic [7:0] reg_wdat = 8'd0;
    wire [7:0] reg_rdat;
    wire busy;
    wire [15:0] ram_adr;
    wire ram_wr;
    wire [7:0] ram_wdat;
    logic [7:0] ram_q;
    wire [15:0] left;
    wire [15:0] right;
    wire valid;
    logic [7:0] ram [0:65535];

    always #5 clk = ~clk;

    // A plain always: the tasks below also write ram, which always_ff forbids
    // (IEEE 1800-2017 9.2.2.4; Questa vlog-7061, VER-061).
    always @(posedge clk) begin
        ram_q <= ram[ram_adr];
        if (busy && ram_wr) ram[ram_adr] <= ram_wdat;
    end

    snes_dsp dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(ce),
        .i_reg_adr(reg_adr), .i_reg_wr(reg_wr), .i_reg_wdat(reg_wdat), .o_reg_rdat(reg_rdat),
        .o_busy(busy), .o_ram_adr(ram_adr), .o_ram_wr(ram_wr), .o_ram_wdat(ram_wdat),
        .i_ram_rdat(ram_q), .o_left(left), .o_right(right), .o_valid(valid)
    );

    // Rate test, on its own for the exhaustive check
    logic [4:0]  rate = 5'd0;
    logic [10:0] cnt_low = 11'd0;
    logic [1:0]  cnt_mod3 = 2'd0;
    logic [2:0]  cnt_mod5 = 3'd0;
    wire         rate_fire;
    snes_dsp_rate u_rate (
        .i_rate(rate), .i_cnt_low(cnt_low), .i_cnt_mod3(cnt_mod3), .i_cnt_mod5(cnt_mod5),
        .o_fire(rate_fire)
    );

    int pass_count = 0;
    int fail_count = 0;
    int busy_clocks = 0;
    int busy_max = 0;
    int sample_count = 0;
    logic [15:0] last_l = 16'd0;
    logic [15:0] last_r = 16'd0;

    always_ff @(posedge clk) begin
        if (busy) begin
            busy_clocks <= busy_clocks + 1;
            if (busy_clocks + 1 > busy_max) busy_max <= busy_clocks + 1;
        end
        else begin
            busy_clocks <= 0;
        end
        if (valid) begin
            sample_count <= sample_count + 1;
            last_l <= left;
            last_r <= right;
        end
    end

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d ($%0h) expected %0d ($%0h)", name, got, got, expected, expected);
        end
    endtask

    task automatic reg_w(input logic [6:0] a, input logic [7:0] d);
        @(negedge clk);
        reg_adr  = a;
        reg_wdat = d;
        reg_wr   = 1'b1;
        @(negedge clk);
        reg_wr = 1'b0;
    endtask

    task automatic reg_r(input logic [6:0] a, output logic [7:0] d);
        @(negedge clk);
        reg_adr = a;
        @(negedge clk);
        @(negedge clk);
        d = reg_rdat;
    endtask

    task automatic run_ce(input int n);
        repeat (n) begin
            @(negedge clk);
            ce = 1'b1;
            @(negedge clk);
            ce = 1'b0;
            repeat (CLOCKS_PER_CE - 2) @(negedge clk);
        end
    endtask

    task automatic run_samples(input int n);
        run_ce(n * CE_PER_SAMPLE);
    endtask

    task automatic reg_check(input string name, input logic [6:0] a, input int expected);
        logic [7:0] d;
        reg_r(a, d);
        check(name, int'(d), expected);
    endtask

    // Fill the BRR block at adr with one nibble; header carries the shift, filter and flags.
    task automatic brr_block(input logic [15:0] adr, input logic [7:0] hdr, input logic [3:0] nyb);
        ram[adr] = hdr;
        for (int i = 1; i < 9; i++) ram[adr + 16'(i)] = {nyb, nyb};
    endtask

    task automatic dir_entry(input int srcn, input logic [15:0] start, input logic [15:0] lp);
        ram[DIR_ADR + 16'(4 * srcn) + 16'd0] = start[7:0];
        ram[DIR_ADR + 16'(4 * srcn) + 16'd1] = start[15:8];
        ram[DIR_ADR + 16'(4 * srcn) + 16'd2] = lp[7:0];
        ram[DIR_ADR + 16'(4 * srcn) + 16'd3] = lp[15:8];
    endtask

    // Reset, and every register to zero except FLG, which is unmuted with echo writes off.
    task automatic restart;
        @(negedge clk);
        rst_n = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < 128; i++) reg_w(7'(i), 8'h00);
        reg_w(7'h6C, 8'h20);
        reg_w(7'h5D, DIR_ADR[15:8]);
    endtask

    // Voice 0 steady at position 0: 4096 interpolates to (370 + 1305 + 374 + 0) x 2 = 4098, then
    // x $7F0 >> 11 and even gives 4064. Left: x $40 >> 7 = 2032, x $40 >> 7 = 1016. Right:
    // x $7F >> 7 = 4032, x $7F >> 7 = 4000.
    task automatic play_tone;
        for (int i = 0; i < 4; i++) brr_block(BRR_ADR + 16'(9 * i), SHIFT_12, 4'h1);
        ram[BRR_ADR + 16'd27] = SHIFT_12 | HDR_LOOP;
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h00, 8'h40);
        reg_w(7'h01, 8'h7F);
        reg_w(7'h03, 8'h10);
        reg_w(7'h07, 8'h7F);
        reg_w(7'h0C, 8'h40);
        reg_w(7'h1C, 8'h7F);
        reg_w(7'h4C, 8'h01);
    endtask

    // Key-on decodes 12 samples at pitch 0 and stays there. A silent block first zeroes the
    // buffer, which has no reset, so the block under test starts from p1 = p2 = 0.
    task automatic brr_fresh(input logic [7:0] hdr, input logic [3:0] nyb);
        restart();
        brr_block(BRR_ADR, HDR_LOOP, 4'h0);
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES);
        brr_block(BRR_ADR, hdr, nyb);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES);
    endtask

    localparam int RATE_PERIOD [0:31] = '{
        0, 2048, 1536, 1280, 1024, 768, 640, 512, 384, 320, 256, 192, 160, 128, 96, 80,
        64, 48, 40, 32, 24, 20, 16, 12, 10, 8, 6, 5, 4, 3, 2, 1
    };

    function automatic int rate_offset(input int r);
        if (r == 30 || r == 31 || r == 1) return 0;
        case (r % 3)
            2:       return 1040;
            0:       return 536;
            default: return 0;
        endcase
    endfunction

    initial begin
        logic [7:0] d, prev;
        int n, steps, want;
        logic [14:0] noise;
        logic [14:0] pos;

        for (int i = 0; i < 65536; i++) ram[i] = 8'd0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        //-------------------------------------------------------------------------------
        // Reset value and the rate test against the table, every counter value
        //-------------------------------------------------------------------------------
        reg_check("FLG after reset", 7'h6C, 8'hE0);
        begin
            int bad = 0;
            for (int r = 0; r < 32; r++) begin
                rate = 5'(r);
                for (int c = 0; c < 30720; c++) begin
                    cnt_low  = 11'(c);
                    cnt_mod3 = 2'(c % 3);
                    cnt_mod5 = 3'(c % 5);
                    #1;
                    if (rate_fire !== ((r != 0) && ((c + rate_offset(r)) % RATE_PERIOD[r] == 0)))
                        bad++;
                end
            end
            check("rate test, all rates and counter values", bad, 0);
        end

        //-------------------------------------------------------------------------------
        // Sample rate, a steady tone, ENVX, OUTX, KON and ENDX
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        n = sample_count;
        run_samples(4);
        check("one sample per 32 clocks", sample_count - n, 4);
        check("nothing before the key-on delay", int'(last_l), 0);
        run_samples(KON_SAMPLES + 4);
        check("steady left", int'(last_l), TONE_L);
        check("steady right", int'(last_r), TONE_R);
        reg_check("ENVX", 7'h08, 8'h7F);
        reg_check("OUTX", 7'h09, 8'h0F);
        reg_check("ENVX of a silent voice", 7'h18, 0);
        reg_check("ENDX before the sample ends", 7'h7C, 0);
        run_samples(4 * 16 + KON_SAMPLES);
        reg_check("ENDX set at the loop", 7'h7C, 8'h01);
        check("still playing after the loop", int'(last_l), TONE_L);
        reg_w(7'h7C, 8'hFF);
        reg_check("a write clears ENDX", 7'h7C, 0);
        reg_w(7'h6C, 8'h60);
        run_samples(2);
        check("mute: left", int'(last_l), 0);
        check("mute: right", int'(last_r), 0);
        reg_check("mute leaves OUTX", 7'h09, 8'h0F);
        reg_w(7'h6C, 8'h20);
        reg_w(7'h00, 8'hC0);                            // -64: inverted left
        run_samples(2);
        check("negative voice volume", int'($signed(last_l)), -TONE_L);
        reg_w(7'h00, 8'h40);
        reg_w(7'h0C, 8'hC0);                            // -64: inverted left, from the main volume
        run_samples(2);
        check("negative main volume", int'($signed(last_l)), -TONE_L);
        reg_w(7'h0C, 8'h40);
        reg_w(7'h6C, 8'hA0);
        run_samples(3);
        reg_check("soft reset silences", 7'h08, 0);
        reg_w(7'h6C, 8'h20);
        reg_w(7'h08, 8'h55);                            // Write to ENVX holds until replaced
        reg_check("ENVX register write reads back", 7'h08, 8'h55);

        //-------------------------------------------------------------------------------
        // Release, then the end flag's immediate silence
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        run_samples(KON_SAMPLES + 4);
        reg_w(7'h5C, 8'h01);
        run_samples(4);
        reg_r(7'h08, prev);
        run_samples(32);                                // 32 x 8 down: $100 in level, $10 in ENVX
        reg_r(7'h08, d);
        check("release falls by 8 per sample", int'(prev) - int'(d), 8'h10);
        run_samples(254);
        reg_check("release reaches zero", 7'h08, 0);

        restart();
        brr_block(BRR_ADR, SHIFT_12 | HDR_END, 4'h1);
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h00, 8'h7F);
        reg_w(7'h03, 8'h10);
        reg_w(7'h07, 8'h7F);
        reg_w(7'h0C, 8'h7F);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 16 + 8);
        reg_check("end without loop: ENVX", 7'h08, 0);
        reg_check("end without loop: ENDX", 7'h7C, 8'h01);
        check("end without loop: silence", int'(last_l), 0);

        //-------------------------------------------------------------------------------
        // Envelopes: GAIN ramps at rate 31, ADSR attack to sustain
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        reg_w(7'h07, 8'hDF);                            // Mode 6, rate 31: +$20 per sample
        run_samples(KON_SAMPLES + 2);
        reg_r(7'h08, prev);
        run_samples(8);
        reg_r(7'h08, d);
        check("GAIN linear up: +2 ENVX per sample", int'(d) - int'(prev), 16);
        run_samples(64);
        reg_check("GAIN linear up stops at the top", 7'h08, 8'h7F);
        reg_w(7'h07, 8'h9F);                            // Mode 4, rate 31: -$20 per sample
        run_samples(2);
        reg_r(7'h08, prev);
        run_samples(8);
        reg_r(7'h08, d);
        check("GAIN linear down: -2 ENVX per sample", int'(prev) - int'(d), 16);
        run_samples(64);
        reg_check("GAIN linear down stops at zero", 7'h08, 0);
        reg_w(7'h07, 8'hFF);                            // Mode 7: +$20 up to $600, then +8
        run_samples(60);                                // 48 samples to the bend, then 12 more
        reg_r(7'h08, prev);
        check("GAIN bent line: past the bend", (prev >= 8'h60 && prev < 8'h7F) ? 1 : 0, 1);
        run_samples(8);                                 // 8 x 8 up: $40 in level, 4 in ENVX
        reg_r(7'h08, d);
        check("GAIN bent line: +8 per sample", int'(d) - int'(prev), 4);

        restart();
        play_tone();
        reg_w(7'h07, 8'h00);
        reg_w(7'h06, 8'hE0);                            // Sustain level 7, rate 0: hold
        reg_w(7'h05, 8'h8F);                            // ADSR on, attack $F: +$400 per sample
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 8);
        reg_r(7'h08, d);
        check("ADSR attack reaches the top", (d >= 8'h70) ? 1 : 0, 1);
        reg_r(7'h08, prev);
        run_samples(64);
        reg_r(7'h08, d);
        check("sustain at rate 0 holds", int'(d), int'(prev));

        restart();
        play_tone();
        reg_w(7'h07, 8'h00);
        reg_w(7'h06, 8'h60);                            // Sustain level 3, rate 0: hold
        reg_w(7'h05, 8'hFF);                            // Attack $F; decay 7, every other sample
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 1024);                // About 8 down per 2 samples, then less
        reg_r(7'h08, d);
        // The test runs every sample, the level is stored only when the rate fires: it can stop
        // one step above $300.
        check("decay stops at the sustain level", (d >= 8'h30 && d <= 8'h40) ? 1 : 0, 1);
        reg_r(7'h08, prev);
        run_samples(64);
        reg_r(7'h08, d);
        check("sustain level holds at rate 0", int'(d), int'(prev));

        // A GAIN fall stores a negative hidden level at zero, which counts as past the bend: the
        // first mode 7 step is +8, then the level is small again and the steps are +$20.
        restart();
        play_tone();
        reg_w(7'h07, 8'h9F);
        run_samples(KON_SAMPLES + 2);
        reg_w(7'h07, 8'hFF);
        run_samples(6);
        check("negative hidden level bends once", int'(dut.r_env[0]) & 31, 8);

        //-------------------------------------------------------------------------------
        // Interpolation wraps to 16 bits after its third term: a full-scale negative buffer gives
        // -5920 - 20880 - 5984 = -32784, which wraps to +32752, and the fourth term is 0.
        // x $7F0 >> 11, even: 32496; x $40 >> 7 twice: 8124.
        //-------------------------------------------------------------------------------
        restart();
        brr_block(BRR_ADR, SHIFT_12 | HDR_LOOP, 4'h8);
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h00, 8'h40);
        reg_w(7'h03, 8'h10);
        reg_w(7'h07, 8'h7F);
        reg_w(7'h0C, 8'h40);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 8);
        check("interpolation wraps to 16 bits", int'($signed(last_l)), 8124);

        //-------------------------------------------------------------------------------
        // A write to ENVX or OUTX just before the voice's step replaces its latch. Voice 0 latches
        // OUTX in phase 1 and stores it in phase 3; ENVX in phases 2 and 4.
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        run_samples(KON_SAMPLES + 8);
        run_ce(2);
        reg_w(7'h09, 8'h55);
        run_ce(2);
        reg_check("a write before the step replaces OUTX", 7'h09, 8'h55);
        run_ce(28);
        run_ce(3);
        reg_w(7'h08, 8'h33);
        run_ce(2);
        reg_check("a write before the step replaces ENVX", 7'h08, 8'h33);

        //-------------------------------------------------------------------------------
        // Noise: the shift register and its output
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        reg_w(7'h3D, 8'h01);
        reg_w(7'h6C, 8'h20 | 8'h1F);                    // Noise rate 31: once per sample
        run_samples(KON_SAMPLES + 2);
        noise = dut.r_noise;
        n = sample_count;
        run_samples(16);
        steps = sample_count - n;
        for (int i = 0; i < steps; i++) noise = {noise[1] ^ noise[0], noise[14:1]};
        check("noise shift register", int'(dut.r_noise), int'(noise));
        check("noise reaches the output", (last_l != 16'(TONE_L)) ? 1 : 0, 1);
        // The value in the register now plays in the next sample: doubled to 16 bits, signed;
        // x $7F0 >> 11, even; then x $40 >> 7 twice.
        noise = dut.r_noise;
        run_samples(1);
        want = int'(16'($signed({noise, 1'b0})));
        if (noise[14]) want -= 65536;
        want = (want * 2032) >> 11;
        want = want & ~1;
        want = (want * 64) >> 7;
        want = (want * 64) >> 7;
        check("noise output value", int'($signed(last_l)), want);

        //-------------------------------------------------------------------------------
        // Pitch modulation of voice 1 by voice 0: (4064 >> 5) x $1000 >> 10 = 508
        //-------------------------------------------------------------------------------
        restart();
        play_tone();
        dir_entry(1, BRR_ADR, BRR_ADR);
        reg_w(7'h13, 8'h10);
        reg_w(7'h17, 8'h7F);
        reg_w(7'h2D, 8'h02);
        reg_w(7'h4C, 8'h03);
        run_samples(KON_SAMPLES + 4);
        pos = dut.r_interp_pos[1];
        run_samples(1);
        want = int'(pos & 15'h3FFF) + 16'h1000 + 508;
        check("pitch modulation", int'(dut.r_interp_pos[1]), want);

        // Voice 0 has no pitch modulation, though voice 7 before it is loud.
        restart();
        play_tone();
        dir_entry(7, BRR_ADR, BRR_ADR);
        reg_w(7'h74, 8'h07);
        reg_w(7'h73, 8'h10);
        reg_w(7'h77, 8'h7F);
        reg_w(7'h2D, 8'h01);
        reg_w(7'h4C, 8'h81);
        run_samples(KON_SAMPLES + 4);
        pos = dut.r_interp_pos[0];
        run_samples(1);
        want = int'(pos & 15'h3FFF) + 16'h1000;
        check("voice 0 ignores PMON", int'(dut.r_interp_pos[0]), want);

        // The rate counter wraps from 0 to 30719 at the sample's misc step.
        restart();
        force dut.r_counter = 15'd1;
        @(negedge clk);
        release dut.r_counter;
        run_samples(2);
        check("rate counter wraps", int'(dut.r_counter), 30719);

        //-------------------------------------------------------------------------------
        // BRR: shifts above 12 and each filter, against the buffer after one block
        //-------------------------------------------------------------------------------
        restart();
        brr_block(BRR_ADR, 8'hD0 | HDR_LOOP, 4'hF);     // Shift 13, negative: -$800, doubled
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h03, 8'h10);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 4);
        check("invalid shift: negative nibble", int'($signed(dut.r_buf[0])), -4096);
        restart();
        brr_block(BRR_ADR, 8'hD0 | HDR_LOOP, 4'h7);     // Shift 13, positive: 0
        dir_entry(0, BRR_ADR, BRR_ADR);
        reg_w(7'h03, 8'h10);
        reg_w(7'h4C, 8'h01);
        run_samples(KON_SAMPLES + 4);
        check("invalid shift: positive nibble", int'(dut.r_buf[0]), 0);
        // Shift 8, nibble 1: s = 128. Each block starts with p1 = p2 = 0, so the first sample is
        // 128, doubled to 256; the second has p1 = 256. Filter 1: 128 + 128 - 8 = 248.
        brr_fresh(8'h80 | 8'h04 | HDR_LOOP, 4'h1);
        check("filter 1, first sample", int'(dut.r_buf[0]), 256);
        check("filter 1, second sample", int'(dut.r_buf[1]), 2 * 248);
        // Filter 2: 128 + 256 + ((256 x -3) >> 6) = 372.
        brr_fresh(8'h80 | 8'h08 | HDR_LOOP, 4'h1);
        check("filter 2, second sample", int'(dut.r_buf[1]), 2 * 372);
        // Filter 3: 128 + 256 + ((256 x -13) >> 7) = 358.
        brr_fresh(8'h80 | 8'h0C | HDR_LOOP, 4'h1);
        check("filter 3, second sample", int'(dut.r_buf[1]), 2 * 358);

        //-------------------------------------------------------------------------------
        // Echo: writes to RAM, the delay and the FIR, then the read-only flag
        //-------------------------------------------------------------------------------
        restart();
        for (int i = 0; i < 8192; i++) ram[ECHO_ADR + 16'(i)] = 8'd0;
        play_tone();
        reg_w(7'h4D, 8'h01);                            // Voice 0 to echo
        reg_w(7'h6D, ECHO_ADR[15:8]);
        reg_w(7'h7D, 8'h01);                            // 2 KB: 512 samples
        reg_w(7'h7F, 8'h40);                            // Last FIR tap, newest sample: x 1
        reg_w(7'h2C, 8'h40);                            // Echo volume: x 1/2
        reg_w(7'h6C, 8'h00);                            // Echo writes on
        run_samples(KON_SAMPLES + 8);
        check("no echo yet", int'(last_l), TONE_L);
        run_samples(300);
        check("no echo before the delay", int'(last_l), TONE_L);
        check("echo buffer, left low byte", int'(ram[ECHO_ADR]), 0);    // First slot, old read
        run_samples(4);
        n = 0;
        for (int i = 0; i < 2048; i += 4)
            if ({ram[ECHO_ADR + 16'(i) + 16'd1], ram[ECHO_ADR + 16'(i)]} == 16'(TONE_AMP_L)) n++;
        check("echo buffer has the voice left", (n >= 8) ? 1 : 0, 1);
        run_samples(512);
        // Echoed 2032 >> 1 = 1016 x $40 >> 6 = 1016, even; x $40 >> 7 = 508.
        check("echo at the delay", int'(last_l), TONE_L + 508);
        reg_w(7'h0D, 8'h40);                            // Feedback x 1/2
        run_samples(4);
        // Feedback: 2032 + 1016 x $40 >> 7 = 2540 written from here on.
        n = 0;
        for (int i = 0; i < 2048; i += 4)
            if ({ram[ECHO_ADR + 16'(i) + 16'd1], ram[ECHO_ADR + 16'(i)]} == 16'd2540) n++;
        check("echo feedback", (n >= 1) ? 1 : 0, 1);
        reg_w(7'h0D, 8'hC0);                            // -64: 2032 - 508
        run_samples(4);
        n = 0;
        for (int i = 0; i < 2048; i += 4)
            if ({ram[ECHO_ADR + 16'(i) + 16'd1], ram[ECHO_ADR + 16'(i)]} == 16'd1524) n++;
        check("negative echo feedback", (n >= 1) ? 1 : 0, 1);
        reg_w(7'h6C, 8'h20);                            // Echo writes off
        run_samples(4);
        for (int i = 0; i < 2048; i++) ram[ECHO_ADR + 16'(i)] = 8'hA5;
        run_samples(520);
        n = 0;
        for (int i = 0; i < 2048; i++) if (ram[ECHO_ADR + 16'(i)] != 8'hA5) n++;
        check("FLG bit 5 stops echo writes", n, 0);

        // FIR taps with no voices: slot k of the buffer holds 8k, so a tap of x 1 and echo volume
        // x 1/2 gives 2k. Tap 7 is the newest sample and tap 0 the one 7 samples older.
        restart();
        for (int i = 0; i < 512; i++) begin
            ram[ECHO_ADR + 16'(4 * i) + 16'd0] = 8'(8 * i);
            ram[ECHO_ADR + 16'(4 * i) + 16'd1] = 8'((8 * i) >> 8);
        end
        reg_w(7'h6D, ECHO_ADR[15:8]);
        reg_w(7'h7D, 8'h01);
        reg_w(7'h2C, 8'h40);
        reg_w(7'h7F, 8'h40);
        run_samples(24);
        n = 0;
        repeat (4) begin
            run_samples(1);
            if (int'(last_l) == 2 * (int'(dut.r_echo_ptr - ECHO_ADR) / 4)) n++;
        end
        check("FIR tap 7 is the newest sample", n, 4);
        reg_w(7'h7F, 8'h00);
        reg_w(7'h0F, 8'h40);
        run_samples(24);
        n = 0;
        repeat (4) begin
            run_samples(1);
            if (int'(last_l) == 2 * ((int'(dut.r_echo_ptr - ECHO_ADR) / 4) - 7)) n++;
        end
        check("FIR tap 0 is 7 samples older", n, 4);
        reg_w(7'h2C, 8'hC0);                            // Negative echo volume
        run_samples(2);
        check("negative echo volume", int'($signed(last_l)),
              -2 * ((int'(dut.r_echo_ptr - ECHO_ADR) / 4) - 7));

        //-------------------------------------------------------------------------------
        // The CPU keeps its part of the RAM port
        //-------------------------------------------------------------------------------
        check("longest phase within the limit", (busy_max <= MAX_BUSY_CLOCKS) ? 1 : 0, 1);

        $display("snes_dsp_tb: %0d PASS, %0d FAIL (longest phase %0d clocks)",
                 pass_count, fail_count, busy_max);
        if (fail_count != 0) $fatal(1, "snes_dsp_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
