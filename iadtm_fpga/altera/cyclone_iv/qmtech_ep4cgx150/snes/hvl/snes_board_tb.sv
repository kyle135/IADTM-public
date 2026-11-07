`timescale 1ns/1ps
`default_nettype none

// snes_board running the demo cartridge from reset, with only its board outputs to look at: the
// VGA picture has the eight bars and a sprite that moves, sync keeps time, and audio plays a tone.
// +ROMHEX=<file> +FRAME_OUT=<file>
module snes_board_tb;
    localparam int LINE_CLOCKS  = 682;
    localparam int FRAMES       = 14;       // The demo uploads its sound first
    localparam int LINE_ACTIVE  = 512;
    localparam int ACTIVE_LINE  = 40;       // VGA line of the bar check, from the first active
    localparam int SPRITE_LINE  = 212;      // VGA line through the sprite (Y = 104: lines 105-112)
    localparam int BAR_PIXELS   = 64;       // 512 / 8
    localparam logic [14:0] SPRITE_COLOR = 15'h4210;
    localparam logic [14:0] BARS [0:7] = '{
        15'h7FFF, 15'h03FF, 15'h7FE0, 15'h03E0, 15'h7C1F, 15'h001F, 15'h7C00, 15'h1084
    };

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    wire hsync, vsync, audio_l, audio_r, frame, overrun;
    wire [4:0] r, g, b;

    always #23.28 clk = ~clk;

    snes_board dut (
        .i_clk(clk), .i_rst_n(rst_n), .o_hsync(hsync), .o_vsync(vsync), .o_r(r), .o_g(g), .o_b(b),
        .o_audio_l(audio_l), .o_audio_r(audio_r), .o_frame(frame), .o_overrun(overrun)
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

    logic [14:0] picture [0:524*512-1];
    int line = -1, col_clock = 0, active_col = 0;
    logic hsync_q = 1'b1, vsync_q = 1'b1;
    int vga_lines_in_frame = 0, frames = 0, frame_lines = 0, sync_errors = 0;

    always @(negedge clk) begin
        hsync_q <= hsync;
        vsync_q <= vsync;
        if (hsync_q && !hsync) begin
            col_clock <= 0;
            if (line >= 0 && col_clock != LINE_CLOCKS - 1 && frames > 2) sync_errors <= sync_errors + 1;
            line <= line + 1;
        end
        else col_clock <= col_clock + 1;
        if (vsync_q && !vsync) begin
            frames <= frames + 1;
            frame_lines <= line;
            line <= 0;
        end
        if (dut.u_vga.o_active) begin
            if (line >= 0 && line < 524 && active_col < LINE_ACTIVE) picture[line * 512 + active_col] <= {b, g, r};
            active_col <= active_col + 1;
        end
        else active_col <= 0;
    end

    // Audio through a filter like the RC on the pins
    real level_l = 0.0;
    real peak_l = 0.0;
    real low_l = 0.0;
    localparam real FILTER_K = 0.002;
    logic audio_armed = 1'b0;
    always @(posedge clk) begin
        level_l <= level_l + FILTER_K * ((audio_l ? 1.0 : -1.0) - level_l);
        if (audio_armed && level_l > peak_l) peak_l <= level_l;
        if (audio_armed && level_l < low_l) low_l <= level_l;
    end

    // The first line of the bars is VGA line 56 after vsync in this frame layout; search for it.
    function automatic int first_active_line();
        for (int y = 0; y < 524; y++)
            if (picture[y * 512 + 2] != 15'd0) return y;
        return -1;
    endfunction

    function automatic int bar_errors(input int y);
        int errors = 0;
        for (int x = 0; x < LINE_ACTIVE; x++)
            if (picture[y * 512 + x] != BARS[x / BAR_PIXELS]) errors++;
        return errors;
    endfunction

    // Column of the sprite, -1 if the line is only bars
    function automatic int sprite_x(input int y);
        for (int x = 0; x < LINE_ACTIVE; x++)
            if (picture[y * 512 + x] == SPRITE_COLOR) return x;
        return -1;
    endfunction

    initial begin
        string rom, out;
        int top, sx0, sx1, fd;
        if (!$value$plusargs("ROMHEX=%s", rom)) $fatal(1, "need +ROMHEX=");
        $readmemh(rom, dut.r_rom);
        repeat (6) @(negedge clk);
        rst_n = 1'b1;
        wait (frames >= FRAMES);
        audio_armed = 1'b1;
        wait (frames >= FRAMES + 1);
        @(negedge clk);
        top = first_active_line();
        check("a picture appears", top >= 0, $sformatf("first line %0d", top));
        check("each line is 680 clocks", sync_errors == 0, $sformatf("%0d errors", sync_errors));
        check("frames have 524 VGA lines", frame_lines == 524 || frame_lines == 523, $sformatf("%0d", frame_lines));
        check("eight bars on a line", bar_errors(top + ACTIVE_LINE) == 0, $sformatf("%0d pixels wrong", bar_errors(top + ACTIVE_LINE)));
        sx0 = sprite_x(top + SPRITE_LINE);
        check("the sprite shows", sx0 >= 0);
        out = "";
        if ($value$plusargs("FRAME_OUT=%s", out)) begin
            fd = $fopen(out, "w");
            for (int i = 0; i < 524 * 512; i++) $fdisplay(fd, "%04x", picture[i]);
            $fclose(fd);
        end
        wait (frames >= FRAMES + 3);
        @(negedge clk);
        sx1 = sprite_x(top + SPRITE_LINE);
        check("the sprite moves", sx1 >= 0 && sx1 != sx0, $sformatf("x %0d then %0d", sx0, sx1));
        check("audio plays", (peak_l - low_l) > 0.05, $sformatf("swing %f", peak_l - low_l));
        check("no line ran out of time", !overrun);
        $display("snes_board_tb: %0d PASS, %0d FAIL (picture from line %0d, sprite x %0d then %0d, audio swing %.3f)",
                 pass_count, fail_count, top, sx0, sx1, peak_l - low_l);
        if (fail_count != 0) $fatal(1, "snes_board_tb failed");
        $finish;
    end

    initial begin
        #2000000000;
        $fatal(1, "timeout: %0d frames, line %0d, PC %06x", frames, line, dut.u_snes.w_adr);
    end
endmodule
`default_nettype wire
