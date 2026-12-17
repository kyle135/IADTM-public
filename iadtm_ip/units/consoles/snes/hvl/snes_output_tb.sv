// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Board outputs. snes_vga_out: line and frame timing within what a monitor accepts for 640 x 480,
// and every pixel of every doubled line where it belongs. snes_audio_sdm: through a filter like
// the board's RC, the bit stream gives back DC levels and a tone, at 3/4 scale, and stays stable
// at full scale.
module snes_output_tb;
    localparam int CLOCKS_PER_LINE = 1364;
    localparam int DOTS_PER_LINE   = 340;
    localparam int LINES           = 262;
    localparam int H_FIRST         = 22;
    localparam int FRAMES          = 3;
    localparam real MHZ            = 21.47727;
    // Limits around the 640 x 480 timing monitors lock to
    localparam real H_KHZ_MIN      = 30.0;
    localparam real H_KHZ_MAX      = 33.0;
    localparam real V_HZ_MIN       = 56.0;
    localparam real V_HZ_MAX       = 65.0;
    localparam int  LINE_ACTIVE    = 512;
    localparam int  FRAME_ACTIVE   = 2 * 239;
    localparam int  AUDIO_SETTLE   = 200000;        // Clocks for the filter to settle
    localparam int  AUDIO_AVERAGE  = 400000;
    localparam real AUDIO_TOLERANCE = 0.002;        // Of full scale

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [8:0] v = 9'd0;
    logic pix_valid = 1'b0;
    logic [7:0] pix_x = 8'd0;
    logic [14:0] pix_main = 15'd0;
    logic [14:0] pix_sub = 15'd0;
    wire hsync, vsync, active;
    wire [4:0] r, g, b;
    logic [15:0] sample = 16'd0;
    logic sample_valid = 1'b0;
    wire audio_bit;

    always #23.28 clk = ~clk;                       // 21.477 MHz

    snes_vga_out u_vga (
        .i_clk(clk), .i_rst_n(rst_n), .i_v(v), .i_pix_valid(pix_valid), .i_x(pix_x),
        .i_main(pix_main), .i_sub(pix_sub), .o_hsync(hsync), .o_vsync(vsync), .o_active(active),
        .o_r(r), .o_g(g), .o_b(b)
    );

    snes_audio_sdm u_sdm (
        .i_clk(clk), .i_rst_n(rst_n), .i_sample(sample), .i_valid(sample_valid), .o_bit(audio_bit)
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s %s", name, detail);
        end
    endtask

    // The picture's color at a place: every field differs, and main from sub.
    function automatic logic [14:0] color_of(input int line, input int col, input bit is_sub);
        return 15'((line * 37) ^ (col * 11) ^ (is_sub ? 15'h2AAA : 15'h0000));
    endfunction

    // Monitor: measure the VGA outputs and compare the picture
    int clock_count = 0;
    int hsync_fall_prev = -1, vsync_fall_prev = -1;
    int hsync_periods_min = 0, hsync_periods_max = 0;
    int hsync_low_min = 0, hsync_low_max = 0, hsync_fall_at = 0;
    int vsync_period = 0, vsync_low = 0, vsync_fall_at = 0, vsync_low_lines = 0;
    int active_run = 0, active_max = 0, active_lines_in_frame = 0, active_lines_last = 0;
    int line_after_vsync = -1;
    int pixel_errors = 0, pixels_seen = 0, frames_seen = 0;
    logic hsync_q = 1'b1, vsync_q = 1'b1, active_q = 1'b0;

    // The display line each VGA line shows, known from the SNES line driving it.
    int vga_col = 0;
    always @(posedge clk) if (rst_n) begin
        clock_count <= clock_count + 1;
        hsync_q <= hsync;
        vsync_q <= vsync;
        active_q <= active;
        if (hsync_q && !hsync) begin
            if (hsync_fall_prev >= 0) begin
                if (clock_count - hsync_fall_prev < hsync_periods_min) hsync_periods_min <= clock_count - hsync_fall_prev;
                if (clock_count - hsync_fall_prev > hsync_periods_max) hsync_periods_max <= clock_count - hsync_fall_prev;
            end
            hsync_fall_prev <= clock_count;
            hsync_fall_at <= clock_count;
        end
        if (!hsync_q && hsync) begin
            if (clock_count - hsync_fall_at < hsync_low_min) hsync_low_min <= clock_count - hsync_fall_at;
            if (clock_count - hsync_fall_at > hsync_low_max) hsync_low_max <= clock_count - hsync_fall_at;
        end
        if (vsync_q && !vsync) begin
            if (vsync_fall_prev >= 0) vsync_period <= clock_count - vsync_fall_prev;
            vsync_fall_prev <= clock_count;
            vsync_fall_at <= clock_count;
            active_lines_last <= active_lines_in_frame;
            active_lines_in_frame <= 0;
            frames_seen <= frames_seen + 1;
        end
        if (!vsync_q && vsync) vsync_low <= clock_count - vsync_fall_at;
        if (active) begin
            active_run <= active_run + 1;
            vga_col <= vga_col + 1;
        end
        else begin
            if (active_q) begin
                if (active_run > active_max) active_max <= active_run;
                active_lines_in_frame <= active_lines_in_frame + 1;
            end
            active_run <= 0;
            vga_col <= 0;
        end
    end

    // Picture check: the SNES line sets which display line is showing (two lines behind).
    always @(negedge clk) if (rst_n && active) begin
        automatic int line = int'(v) - 2;
        automatic int col = vga_col / 2;
        automatic logic [14:0] want = color_of(line, col, (vga_col % 2) == 0);
        pixels_seen++;
        if ({b, g, r} !== want) begin
            pixel_errors++;
            if (pixel_errors <= 5)
                $display("pixel: SNES line %0d VGA col %0d: %04x want %04x", v, vga_col, {b, g, r}, want);
        end
    end

    // A run of SNES lines sending the picture
    task automatic run_frames(input int frames);
        for (int f = 0; f < frames; f++) begin
            for (int line = 0; line < LINES; line++) begin
                for (int dot = 0; dot < DOTS_PER_LINE; dot++) begin
                    @(negedge clk);
                    if (dot == 0) v = 9'(line);
                    // Line y arrives during SNES line y + 1, like the PPU's output.
                    if (dot >= H_FIRST && dot < H_FIRST + 256 && line >= 2 && line <= 240) begin
                        pix_valid = 1'b1;
                        pix_x     = 8'(dot - H_FIRST);
                        pix_main  = color_of(line - 1, dot - H_FIRST, 1'b0);
                        pix_sub   = color_of(line - 1, dot - H_FIRST, 1'b1);
                    end
                    @(negedge clk);
                    pix_valid = 1'b0;
                    repeat ((dot == 323 || dot == 327) ? 4 : 2) @(negedge clk);    // Two long dots
                end
            end
        end
    endtask

    // Audio: a one-pole filter over the bit stream, like the RC on the pins
    real filtered = 0.0;
    localparam real FILTER_K = 0.0015;              // About 5 kHz at this clock
    always @(posedge clk) filtered <= filtered + FILTER_K * ((audio_bit ? 1.0 : -1.0) - filtered);

    task automatic set_sample(input int s);
        @(negedge clk);
        sample = 16'(s);
        sample_valid = 1'b1;
        @(negedge clk);
        sample_valid = 1'b0;
    endtask

    task automatic dc_check(input int s);
        real sum = 0.0;
        real want;
        set_sample(s);
        repeat (AUDIO_SETTLE) @(negedge clk);
        repeat (AUDIO_AVERAGE) begin
            @(negedge clk);
            sum += filtered;
        end
        sum /= AUDIO_AVERAGE;
        want = (0.75 * real'(s)) / 32768.0;
        check($sformatf("DC level %0d", s), (sum > want - AUDIO_TOLERANCE) && (sum < want + AUDIO_TOLERANCE),
              $sformatf("got %f want %f", sum, want));
    endtask

    initial begin
        real tone_in_i, tone_in_q, level, pi2;
        int tone_samples;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        //-------------------------------------------------------------------------------
        // VGA
        //-------------------------------------------------------------------------------
        run_frames(1);                              // The counters align on the first lines
        hsync_periods_min = 1 << 30;
        hsync_periods_max = 0;
        hsync_low_min = 1 << 30;
        hsync_low_max = 0;
        run_frames(FRAMES);
        begin
            automatic real h_khz = MHZ * 1000.0 / real'(hsync_periods_max);
            automatic real v_hz  = MHZ * 1.0e6 / real'(vsync_period);
            check("line period is steady", hsync_periods_max == 682 && hsync_periods_min == 682,
                  $sformatf("%0d..%0d clocks", hsync_periods_min, hsync_periods_max));
            check("line rate in a monitor's range", h_khz > H_KHZ_MIN && h_khz < H_KHZ_MAX, $sformatf("%f kHz", h_khz));
            check("frame rate in a monitor's range", v_hz > V_HZ_MIN && v_hz < V_HZ_MAX, $sformatf("%f Hz", v_hz));
            check("hsync width", hsync_low_min == 82 && hsync_low_max == 82, $sformatf("%0d..%0d", hsync_low_min, hsync_low_max));
            check("vsync is two VGA lines", vsync_low == CLOCKS_PER_LINE, $sformatf("%0d clocks", vsync_low));
            check("512 pixels a line", active_max == LINE_ACTIVE, $sformatf("%0d", active_max));
            check("each SNES line shows twice", active_lines_last == FRAME_ACTIVE, $sformatf("%0d", active_lines_last));
            check("picture correct", pixel_errors == 0 && pixels_seen > 0, $sformatf("%0d errors in %0d pixels", pixel_errors, pixels_seen));
            $display("VGA: %.2f kHz, %.2f Hz, %0d pixels checked", h_khz, v_hz, pixels_seen);
        end

        //-------------------------------------------------------------------------------
        // Audio
        //-------------------------------------------------------------------------------
        dc_check(0);
        dc_check(16384);
        dc_check(-16384);
        dc_check(32767);
        dc_check(-32768);

        // A tone at 32 kHz samples: its 1 kHz level through the filter, by correlation.
        pi2 = 6.283185307;
        tone_in_i = 0.0;
        tone_in_q = 0.0;
        tone_samples = 0;
        for (int n = 0; n < 32000 / 10; n++) begin
            automatic real ph = pi2 * real'(n) / 32.0;
            set_sample(int'(16384.0 * $sin(ph)));
            repeat (669) begin
                @(negedge clk);
                if (n > 320) begin
                    tone_in_i += filtered * $sin(ph);
                    tone_in_q += filtered * $cos(ph);
                    tone_samples++;
                end
            end
        end
        level = 2.0 * $sqrt(tone_in_i * tone_in_i + tone_in_q * tone_in_q) / real'(tone_samples);
        check("1 kHz tone level", level > 0.35 && level < 0.385, $sformatf("got %f, 0.375 x the filter's response", level));
        $display("audio: 1 kHz tone at %.4f of full scale (input 0.375)", level);

        $display("snes_output_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "snes_output_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
