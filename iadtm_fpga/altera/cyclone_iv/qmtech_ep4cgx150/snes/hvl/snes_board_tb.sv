// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_board running the demo cartridge from reset, with only its board outputs to look at: the
// VGA picture has the eight bars and a sprite that moves, sync keeps time, and audio plays a tone.
// Two modelled pads answer on the controller pins, and steer the sprite.
// +ROMHEX=<file> +FRAME_OUT=<file>
// With +LOAD=<file> it then sends that byte stream (from sw/snes_load.py --out) over the UART at
// CPB clocks a bit, checks that the SNES is held while it arrives and that the loader answers
// "K" and the sum of the ROM bytes, then checks the picture, a sprite move and the sound again, now from the
// SDRAM model, and that WRAM $40 on holds +PROBES=<n> markers and $4F the SRAM's $5A (images
// from sw/snes_demo_rom.py --sfc). The SDRAM model must see no protocol or timing violation.
module snes_board_tb #(parameter int CPB = 23);
    localparam int LINE_CLOCKS  = 682;
    localparam int FRAMES       = 14;       // The demo uploads its sound first
    localparam int LINE_ACTIVE  = 512;
    localparam int ACTIVE_LINE  = 40;       // VGA line of the bar check, from the first active
    localparam int BAR_PIXELS   = 64;       // 512 / 8
    localparam logic [14:0] SPRITE_COLOR = 15'h4210;
    // Pads: shift on the clock's rising edge, answer late, and low is pressed. Buttons in the
    // order of $4218/$4219: B Y Sel St U D L R A X L R, then four that read 0.
    localparam time         PAD_DELAY    = 200ns;
    localparam logic [15:0] MANUAL_PATTERN = 16'h5A50;
    localparam logic [15:0] PAD_RIGHT    = 16'h0100;
    localparam logic [15:0] PAD_LEFT     = 16'h0200;
    localparam logic [15:0] PAD_DOWN     = 16'h0400;
    localparam logic [15:0] PAD_UP       = 16'h0800;
    localparam int          CLK_LOW      = 12;      // Pin clock low time, in clocks
    localparam int          CLOCKS_PER_READ = 16;
    localparam int          STEER_FRAMES = 4;       // Frames a steering rate is measured over
    localparam logic [14:0] BARS [0:7] = '{
        15'h7FFF, 15'h03FF, 15'h7FE0, 15'h03E0, 15'h7C1F, 15'h001F, 15'h7C00, 15'h1084
    };

    logic clk = 1'b0;
    logic clk2 = 1'b0;
    logic rst_n = 1'b0;
    logic rxd = 1'b1;
    wire txd, loading;
    wire sd_clk, sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, sd_dqm, sd_dq_oe, md_oe;
    wire [1:0] sd_ba;
    wire [12:0] sd_a;
    wire [15:0] sd_dq_out, sd_dq_in;
    int n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    wire hsync, vsync, audio_l, audio_r, frame, overrun;
    wire joy_latch, joy_clk1, joy_clk2;
    logic [15:0] pad1 = MANUAL_PATTERN;
    logic [15:0] pad2 = 16'h0000;
    logic [15:0] pad1_sh = 16'h0000;
    logic [15:0] pad2_sh = 16'h0000;
    wire joy_d1_n;
    wire joy_d2_n;
    assign #(PAD_DELAY) joy_d1_n = !pad1_sh[15];
    assign #(PAD_DELAY) joy_d2_n = !pad2_sh[15];
    logic pad_clk1_q = 1'b1;
    logic pad_clk2_q = 1'b1;
    always @(posedge clk) begin
        pad_clk1_q <= joy_clk1;
        pad_clk2_q <= joy_clk2;
        if (joy_latch) begin
            pad1_sh <= pad1;
            pad2_sh <= pad2;
        end
        else begin
            if (joy_clk1 && !pad_clk1_q) pad1_sh <= {pad1_sh[14:0], 1'b1};
            if (joy_clk2 && !pad_clk2_q) pad2_sh <= {pad2_sh[14:0], 1'b1};
        end
    end
    wire [4:0] r, g, b;

    // Both clocks from one process, so each domain sees the other's value from before an edge
    initial forever begin
        #11.64;
        clk2 = 1'b1;
        clk  = !clk;
        #11.64;
        clk2 = 1'b0;
    end

    snes_board #(.CLKS_PER_BIT(CPB)) dut (
        .i_clk(clk), .i_clk2(clk2), .i_rst_n(rst_n), .o_hsync(hsync), .o_vsync(vsync), .o_r(r),
        .o_g(g), .o_b(b), .o_audio_l(audio_l), .o_audio_r(audio_r), .o_sample_l(), .o_sample_r(), .o_joy_latch(joy_latch),
        .o_joy_clk1(joy_clk1), .o_joy_clk2(joy_clk2), .i_joy_d1_n(joy_d1_n), .i_joy_d2_n(joy_d2_n),
        .o_frame(frame), .o_overrun(overrun), .o_loading(loading), .i_rom_we(1'b0), .i_rom_wadr('0), .i_rom_wdat(8'h00), .i_rom_hirom(1'b0), .i_ext_en(1'b0), .i_ext_hirom(1'b0), .i_ext_rom_mask(22'd0), .i_ext_sram_en(1'b0), .i_ext_sram_mask(17'd0), .o_ext_rd(), .o_ext_adr(), .i_ext_dat(8'h00), .i_ext_rdy(1'b1), .i_rxd(rxd), .o_txd(txd),
        .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n), .o_sd_ras_n(sd_ras_n),
        .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n), .o_sd_dqm(sd_dqm), .o_sd_ba(sd_ba),
        .o_sd_a(sd_a), .o_sd_dq(sd_dq_out), .o_sd_dq_oe(sd_dq_oe), .i_sd_dq(sd_dq_in)
    );

    sdram_model #(.COL_BITS(9), .NAME("cart")) sdram (
        .clk(sd_clk), .cke(sd_cke), .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n), .we_n(sd_we_n),
        .ldqm(sd_dqm), .udqm(sd_dqm), .ba(sd_ba), .a(sd_a), .dq_in(sd_dq_out), .ctl_oe(sd_dq_oe),
        .dq_out(sd_dq_in), .dq_oe(md_oe), .n_viol(n_viol), .n_act(n_act), .n_read(n_read),
        .n_write(n_write), .n_ref(n_ref), .n_wbeat(n_wbeat)
    );

    // The PC's side of the UART: 8N1 at CPB clocks a bit, and the replies decoded
    task automatic send_byte(input logic [7:0] v);
        logic [9:0] frame_bits = {1'b1, v, 1'b0};
        for (int i = 0; i < 10; i++) begin
            rxd = frame_bits[i];
            repeat (CPB) @(posedge clk);
        end
    endtask

    logic [7:0] reply [$];
    initial forever begin
        logic [7:0] v;
        @(negedge txd);
        repeat (CPB / 2) @(posedge clk);
        for (int i = 0; i < 8; i++) begin
            repeat (CPB) @(posedge clk);
            v[i] = txd;
        end
        repeat (CPB) @(posedge clk);
        if (txd) reply.push_back(v);
    end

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

    // Where the sprite is in the last whole picture
    task automatic find_sprite(output int x, output int y);
        x = -1;
        y = -1;
        for (int ly = 0; ly < 524 && y < 0; ly++)
            for (int lx = 0; lx < LINE_ACTIVE && y < 0; lx++)
                if (picture[ly * 512 + lx] == SPRITE_COLOR) begin
                    x = lx;
                    y = ly;
                end
    endtask

    task automatic wait_frames(input int n);
        automatic int target = frames + n;
        wait (frames >= target);
        @(negedge clk);
    endtask

    // Pin clock pulses: width, and how many each frame
    int clk1_low = 0, clk2_low = 0, clk_low_min = 1 << 30, clk_low_max = 0;
    int clk1_count = 0, clk2_count = 0, clk1_last = 0, clk2_last = 0;
    logic clk1_q = 1'b1, clk2_q = 1'b1, count_vsync_q = 1'b1;
    always @(posedge clk) if (rst_n) begin
        clk1_q <= joy_clk1;
        clk2_q <= joy_clk2;
        count_vsync_q <= vsync;
        clk1_low <= joy_clk1 ? 0 : clk1_low + 1;
        clk2_low <= joy_clk2 ? 0 : clk2_low + 1;
        if (joy_clk1 && !clk1_q) begin
            clk1_count <= clk1_count + 1;
            if (clk1_low < clk_low_min) clk_low_min <= clk1_low;
            if (clk1_low > clk_low_max) clk_low_max <= clk1_low;
        end
        if (joy_clk2 && !clk2_q) clk2_count <= clk2_count + 1;
        if (count_vsync_q && !vsync) begin
            clk1_last <= clk1_count;
            clk2_last <= clk2_count;
            clk1_count <= 0;
            clk2_count <= 0;
        end
    end

    // Hold buttons and measure how fast the sprite goes, per frame, in SNES pixels.
    task automatic steer(input string name, input logic [15:0] p1, input logic [15:0] p2,
                         input int rate_x, input int rate_y);
        int x0, y0, x1, y1;
        pad1 = p1;
        pad2 = p2;
        wait_frames(2);
        // Stay clear of the wrap at the screen's edges while measuring.
        find_sprite(x0, y0);
        while (x0 < 64 || x0 > LINE_ACTIVE - 96) begin
            wait_frames(1);
            find_sprite(x0, y0);
        end
        wait_frames(STEER_FRAMES);
        find_sprite(x1, y1);
        check({name, " moves the sprite in X"}, (x1 - x0) == 2 * STEER_FRAMES * rate_x,
              $sformatf("x %0d to %0d in %0d frames, want %0d a frame", x0, x1, STEER_FRAMES, rate_x));
        check({name, " moves the sprite in Y"}, (y1 - y0) == 2 * STEER_FRAMES * rate_y,
              $sformatf("y %0d to %0d in %0d frames, want %0d a frame", y0, y1, STEER_FRAMES, rate_y));
        pad1 = 16'h0000;
        pad2 = 16'h0000;
    endtask

    // A cartridge over the UART, then the demo again from the SDRAM
    task automatic load_and_run(input string path);
        int fd, c, n = 0, held = 1, probes = 0, x0, y0;
        logic [7:0] sum = 8'h00;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        void'($value$plusargs("PROBES=%d", probes));
        while ((c = $fgetc(fd)) >= 0) begin
            // From a byte after the 7-byte header (the receiver is a few clocks behind the
            // line) until the last byte, the SNES stays in reset
            if (n >= 8 && (!loading || dut.u_snes.i_rst_n)) held = 0;
            send_byte(8'(c));
            if (n >= 7) sum += 8'(c);
            n++;
        end
        $fclose(fd);
        repeat (40 * CPB) @(posedge clk);
        check("the SNES is held while the ROM arrives", held == 1);
        check("the loader answers K and the sum", reply.size() == 2 && reply[0] == "K" && reply[1] == sum,
              $sformatf("%0d bytes: %02x %02x, want 4b %02x", reply.size(), reply.size() > 0 ? reply[0] : 8'h00,
                        reply.size() > 1 ? reply[1] : 8'h00, sum));
        check("loading ends", !loading && dut.w_loaded);
        $display("snes_board_tb: %0d bytes sent, %s, ROM %0d KB", n, dut.w_hirom ? "HiROM" : "LoROM",
                 (int'(dut.w_rom_mask) + 1) / 1024);
        peak_l = 0.0;
        low_l = 0.0;
        wait_frames(FRAMES);
        begin
            int top = first_active_line();
            check("from SDRAM: a picture appears", top >= 0, $sformatf("first line %0d", top));
            check("from SDRAM: eight bars on a line", top >= 0 && bar_errors(top + ACTIVE_LINE) == 0);
        end
        find_sprite(x0, y0);
        check("from SDRAM: the sprite shows", x0 >= 0 && y0 >= 0);
        steer("from SDRAM: pad 1 Right", PAD_RIGHT, 16'h0000, 3, 0);
        check("from SDRAM: audio plays", (peak_l - low_l) > 0.05, $sformatf("swing %f", peak_l - low_l));
        for (int i = 0; i < probes; i++)
            check($sformatf("far read %0d gets its marker", i), dut.u_snes.r_wram[17'h40 + i] == 8'(8'hA0 + i),
                  $sformatf("%02x, want %02x", dut.u_snes.r_wram[17'h40 + i], 8'hA0 + i));
        if (probes != 0)
            check("SRAM reads back what was written", dut.u_snes.r_wram[17'h4F] == 8'h5A,
                  $sformatf("%02x", dut.u_snes.r_wram[17'h4F]));
        check("no SDRAM violations", n_viol == 0, $sformatf("%0d", n_viol));
        check("from SDRAM: no line ran out of time", !overrun);
        $display("snes_board_tb: SDRAM %0d ACTIVE, %0d READ, %0d WRITE, %0d REFRESH", n_act, n_read,
                 n_write, n_ref);
    endtask

    initial begin
        string rom, out, load;
        int top, sx, sy, fd;
        if (!$value$plusargs("ROMHEX=%s", rom)) $fatal(1, "need +ROMHEX=");
        $readmemh(rom, dut.r_rom);
        repeat (6) @(negedge clk);
        rst_n = 1'b1;
        wait (frames >= FRAMES);
        pad1 = 16'h0000;
        audio_armed = 1'b1;
        wait (frames >= FRAMES + 1);
        @(negedge clk);
        top = first_active_line();
        check("a picture appears", top >= 0, $sformatf("first line %0d", top));
        check("each line is 680 clocks", sync_errors == 0, $sformatf("%0d errors", sync_errors));
        check("frames have 524 VGA lines", frame_lines == 524 || frame_lines == 523, $sformatf("%0d", frame_lines));
        check("eight bars on a line", bar_errors(top + ACTIVE_LINE) == 0, $sformatf("%0d pixels wrong", bar_errors(top + ACTIVE_LINE)));
        find_sprite(sx, sy);
        check("the sprite shows", sx >= 0 && sy >= 0);
        out = "";
        if ($value$plusargs("FRAME_OUT=%s", out)) begin
            fd = $fopen(out, "w");
            for (int i = 0; i < 524 * 512; i++) $fdisplay(fd, "%04x", picture[i]);
            $fclose(fd);
        end
        // The read by hand at startup, through the pins and the pad's delays
        check("$4016 read by hand gets every button", {dut.u_snes.r_wram[17'h11], dut.u_snes.r_wram[17'h10]} == MANUAL_PATTERN,
              $sformatf("%02x%02x, want %04x", dut.u_snes.r_wram[17'h11], dut.u_snes.r_wram[17'h10], MANUAL_PATTERN));
        check("pin clock pulses are the set width", clk_low_min == CLK_LOW && clk_low_max == CLK_LOW,
              $sformatf("%0d..%0d clocks", clk_low_min, clk_low_max));
        check("16 port 1 clocks a frame", clk1_last == CLOCKS_PER_READ, $sformatf("%0d", clk1_last));
        check("16 port 2 clocks a frame", clk2_last == CLOCKS_PER_READ, $sformatf("%0d", clk2_last));
        steer("nothing pressed", 16'h0000, 16'h0000, 1, 0);
        steer("pad 1 Right", PAD_RIGHT, 16'h0000, 3, 0);
        steer("pad 1 Left", PAD_LEFT, 16'h0000, -1, 0);
        steer("pad 1 Up", PAD_UP, 16'h0000, 1, -1);
        steer("pad 1 Down", PAD_DOWN, 16'h0000, 1, 1);
        steer("pad 2 Right", 16'h0000, PAD_RIGHT, 5, 0);
        steer("pads 1 and 2 together", PAD_RIGHT, PAD_RIGHT, 7, 0);
        check("audio plays", (peak_l - low_l) > 0.05, $sformatf("swing %f", peak_l - low_l));
        check("no line ran out of time", !overrun);
        if ($value$plusargs("LOAD=%s", load)) load_and_run(load);
        $display("snes_board_tb: %0d PASS, %0d FAIL (picture from line %0d, audio swing %.3f)",
                 pass_count, fail_count, top, peak_l - low_l);
        if (fail_count != 0) $fatal(1, "snes_board_tb failed");
        $finish;
    end

    initial begin
        #60s;
        $fatal(1, "timeout: %0d frames, line %0d, PC %06x", frames, line, dut.u_snes.w_adr);
    end
endmodule
`default_nettype wire
