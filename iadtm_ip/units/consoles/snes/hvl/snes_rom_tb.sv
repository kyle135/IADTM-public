// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Runs a third-party LoROM or HiROM image on `snes` plus snes_ppu and snes_apu and reads the results
// from VRAM, as text in the layout of the gilyon/snes-tests ROMs (tilemap at word 0), then
// checks that the rendered picture shows the same text:
//   $0032 "Success" or "Failed"   $006E test number   $00A1 "Invalid test order"
//   $00A5/$00C5/$00E5/$0125 A/X/Y/S, $0105 P          $0341 "Press A for next tests..."
// At a cputest failure the bench presses A, so one run reports every failing test;
// spctest stops at its first failure.
// Plusargs: +ROM=<path> (required), +MAX_CLOCKS=<n>, +MAX_REPORT=<n>.
// With +FRAME_OUT=<file> +FRAME_AT=<n> it instead runs to frame n, writes the picture (one hex
// {B,G,R} per pixel, "main sub" pairs, 224 lines of 256) and stops: see sw/ppu_frame.py.
// +WEAVE writes both fields woven instead: 448 lines of 512, one value each, for interlaced ROMs.
// +FRAME_EVERY=<k> also writes <file>.<frame> every k frames, for animated ROMs.
// +JOY1=<hex> holds pad 1's buttons, as in $4218/$4219, from +JOY1_FROM=<frame> to +JOY1_TO=<frame>.
// The cartridge is decoded by snes_cart_map: HiROM when the header at $FFC0 is the valid one (or
// with +HIROM), with the SRAM size its header gives. +CART_LAT=<n> makes ROM reads as slow as
// the board's SDRAM at its worst: after each address change the data is wrong (8'hEE) until n
// clocks later. 0, the default, reads the ROM at once.
// +MISS=<percent> +MISS_LAT=<n> model a cache in front of the ROM: after an address change,
// that share of ROM reads (at random, seed +SEED=<n>) holds i_cart_rdy low with the data wrong
// (8'hEE) for n clocks (default 12), so the core must stretch its cycles until the data is valid.
// With +PROBES=<n> as well, at frame +FRAME_AT WRAM $40 on must hold the markers $A0, $A1 ... and
// $4F the $5A written to SRAM: the far reads of an image from snes_demo_rom.py --sfc.
module snes_rom_tb #(parameter int DUT_CART_LAT = 0);   // The core's CART_LAT (-GDUT_CART_LAT=)
    localparam int ROM_MAX_BYTES  = 4194304;
    localparam int CLOCKS_PER_LINE = 1364;
    localparam int LINES_PER_FRAME = 262;
    localparam int FRAME_CLOCKS   = CLOCKS_PER_LINE * LINES_PER_FRAME;
    localparam int PRESS_FRAMES   = 4;              // A held, then released, this long
    localparam int STALL_FRAMES   = 60;             // No progress: the ROM has hung
    localparam int ADR_STATUS     = 15'h0032;
    localparam int ADR_TEST_NUM   = 15'h006E;
    localparam int ADR_REG_A      = 15'h00A5;
    localparam int ADR_REG_X      = 15'h00C5;
    localparam int ADR_REG_Y      = 15'h00E5;
    localparam int ADR_REG_P      = 15'h0105;
    localparam int ADR_REG_S      = 15'h0125;
    localparam int ADR_INVALID    = 15'h00A1;
    localparam int ADR_PRESS      = 15'h0341;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic joy_a = 1'b0;
    logic [7:0] rom [0:ROM_MAX_BYTES-1];
    logic [21:0] rom_mask = '0;
    logic [7:0] sram [0:131071];
    logic [16:0] sram_mask = '0;
    logic sram_en = 1'b0;
    logic hirom = 1'b0;
    int cart_lat = 0;
    wire [23:0] cart_adr;
    wire cart_wr;
    wire [7:0] bbus_adr, wdat, ppu_dat;
    wire bbus_rd_stb, bbus_wr_stb, ppu_hit, vblank, hblank;
    wire [21:0] rom_adr;
    wire [16:0] sram_adr;
    wire rom_sel, sram_sel;
    // ROM reads as slow as +CART_LAT: wrong until that many clocks after the address changes.
    logic [23:0] lat_adr_q = '0;
    int lat_age = 0;
    logic [7:0] lat_q = 8'hEE;
    // Cache-miss model (+MISS): r_miss_next decides whether the next new address misses.
    int miss_pct = 0, miss_lat = 12, miss_left = 0;
    logic r_miss_next = 1'b0;
    wire adr_new  = (cart_adr != lat_adr_q);
    wire rom_wait = rom_sel && (adr_new ? r_miss_next : (miss_left != 0));
    wire cart_rdy = !rom_wait;
    wire [7:0] cart_dat = sram_sel ? sram[sram_adr] : rom_wait ? 8'hEE
                        : (cart_lat == 0) ? rom[rom_adr] : lat_q;
    always @(posedge clk) begin
        int age;
        r_miss_next <= ($urandom_range(99) < miss_pct);
        if (adr_new) miss_left <= (rom_sel && r_miss_next) ? miss_lat - 1 : 0;
        else if (miss_left != 0) miss_left <= miss_left - 1;
        age = (cart_adr != lat_adr_q) ? 1 : lat_age + 1;
        lat_adr_q <= cart_adr;
        lat_age   <= (age > 255) ? 255 : age;
        lat_q     <= (age >= cart_lat) ? rom[rom_adr] : 8'hEE;
        if (cart_wr && sram_sel) sram[sram_adr] <= wdat;
    end

    snes_cart_map map (
        .i_adr(cart_adr), .i_hirom(hirom), .i_rom_mask(rom_mask), .i_sram_en(sram_en),
        .i_sram_mask(sram_mask), .o_rom_sel(rom_sel), .o_rom_adr(rom_adr), .o_sram_sel(sram_sel),
        .o_sram_adr(sram_adr)
    );
    wire [31:0] apu_to, apu_from;
    wire [3:0] apu_wr;
    wire [8:0] h, v;
    wire field;
    wire [415:0] regs;
    logic [14:0] weave [0:448*512-1];
    // A scripted pad, in the core's polarity: 1 is pressed.
    wire joy_latch, joy_clk1;
    logic [15:0] pad1_buttons = 16'h0000;
    logic [15:0] pad1_held = 16'h0000;
    logic [15:0] pad1_sh = 16'h0000;
    int pad1_from = 0, pad1_to = 0, frame_count = 0;
    logic v_is_0_q = 1'b0;
    always @(posedge clk) begin
        v_is_0_q <= (v == 9'd0);
        if ((v == 9'd0) && !v_is_0_q) begin
            frame_count <= frame_count + 1;
            pad1_held <= (frame_count >= pad1_from && frame_count < pad1_to) ? pad1_buttons : 16'h0000;
        end
        if (joy_latch)     pad1_sh <= pad1_held;
        else if (joy_clk1) pad1_sh <= {pad1_sh[14:0], 1'b1};
    end
    wire dot_tick, pix_valid, overrun;
    wire [7:0] pix_x, pix_y;
    wire [14:0] pix_main, pix_sub;
    logic [14:0] frame_main [0:240*256-1];
    logic [14:0] frame_sub [0:240*256-1];

    always #5 clk = ~clk;

    snes #(.CART_LAT(DUT_CART_LAT)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1({1'b0, joy_a || pad1_sh[15]}), .i_port2(2'b00),
        .i_overscan(regs[8*8'h33 + 2]), .i_interlace(regs[8*8'h33]), .o_field(field), .i_cart_dat(cart_dat), .i_cart_rdy(cart_rdy),
        .i_bbus_dat(ppu_hit ? ppu_dat : 8'h00), .i_abort_n(1'b1), .i_apu_from(apu_from),
        .o_cart_adr(cart_adr), .o_cart_rd(), .o_cart_wr(cart_wr), .o_bbus_adr(bbus_adr),
        .o_bbus_rd(), .o_bbus_wr(), .o_bbus_rd_stb(bbus_rd_stb), .o_bbus_wr_stb(bbus_wr_stb),
        .o_wdat(wdat), .o_joy_latch(joy_latch), .o_joy_clk1(joy_clk1), .o_joy_clk2(), .o_dot_tick(dot_tick), .o_h(h),
        .o_v(v), .o_vblank(vblank), .o_hblank(hblank), .o_apu_to(apu_to), .o_apu_wr(apu_wr)
    );

    snes_apu apu (
        .i_clk(clk), .i_rst_n(rst_n), .i_apu_to(apu_to), .i_apu_wr(apu_wr), .o_apu_from(apu_from),
        .o_left(), .o_right(), .o_valid()
    );

    snes_ppu ppu (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(bbus_adr), .i_dat(wdat),
        .i_wr_stb(bbus_wr_stb), .i_rd_stb(bbus_rd_stb), .o_dat(ppu_dat), .o_hit(ppu_hit),
        .i_vblank(vblank), .i_hblank(hblank), .i_h(h), .i_v(v), .i_dot_tick(dot_tick), .i_field(field), .o_regs(regs),
        .o_pix_valid(pix_valid), .o_x(pix_x), .o_y(pix_y), .o_main(pix_main), .o_sub(pix_sub),
        .o_overrun(overrun)
    );

    always @(posedge clk) begin
        if (pix_valid && pix_y >= 8'd1 && pix_y <= 8'd239) begin
            frame_main[(int'(pix_y) - 1) * 256 + int'(pix_x)] <= pix_main;
            frame_sub[(int'(pix_y) - 1) * 256 + int'(pix_x)]  <= pix_sub;
            // Both fields woven together, half-pixel then pixel
            if (pix_y <= 8'd224) begin
                weave[((int'(pix_y) - 1) * 2 + int'(field)) * 512 + int'(pix_x) * 2]     <= pix_sub;
                weave[((int'(pix_y) - 1) * 2 + int'(field)) * 512 + int'(pix_x) * 2 + 1] <= pix_main;
            end
        end
    end

    task automatic write_frame(input string out_path);
        int fd;
        fd = $fopen(out_path, "w");
        if (fd == 0) $fatal(1, "cannot open %s", out_path);
        if ($test$plusargs("WEAVE"))
            for (int i = 0; i < 448 * 512; i++) $fdisplay(fd, "%04x", weave[i]);
        else
            for (int i = 0; i < 224 * 256; i++) $fdisplay(fd, "%04x %04x", frame_main[i], frame_sub[i]);
        $fclose(fd);
    endtask

    // Read one line of text from the picture: each cell of the display must show exactly the font's
    // glyph for the expected character, lit where the glyph has color and background elsewhere.
    // The tilemap plays no part, so this fails if the renderer draws anything else.
    function automatic int picture_text_errors(input int adr, input string text);
        int errors = 0;
        int depth_words = (ppu.r_regs[8*5 +: 3] == 3'd0) ? 1 : 2;
        int chr_base = int'(ppu.r_regs[8*8'h0B +: 4]) << 12;
        int vofs = int'(ppu.r_bg_vofs[9:0]);
        int cell_x = adr & 31;
        int cell_y = adr >> 5;
        logic [14:0] bg = frame_main[0];
        for (int c = 0; c < text.len(); c++) begin
            int tile_words = 8 * depth_words;
            int glyph = chr_base + int'(text[c]) * tile_words;
            for (int row = 0; row < 8; row++) begin
                int line = cell_y * 8 + row - vofs;     // Display line
                logic [15:0] w = 16'd0;
                w[7:0]  = ppu.r_vram_lo[15'(glyph + row)];
                w[15:8] = ppu.r_vram_hi[15'(glyph + row)];
                for (int col = 0; col < 8; col++) begin
                    logic lit = w[7 - col] || w[15 - col];
                    logic shown = frame_main[(line - 1) * 256 + (cell_x + c) * 8 + col] != bg;
                    if (lit !== shown) errors++;
                end
            end
        end
        return errors;
    endfunction

    function automatic string vram_text(input int adr, input int len);
        string s = "";
        for (int i = 0; i < len; i++) s = {s, string'(ppu.r_vram_lo[15'(adr + i)])};
        return s;
    endfunction

    task automatic load_rom(input string path);
        int fd, c, n = 0;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open ROM %s", path);
        while (n < ROM_MAX_BYTES) begin
            c = $fgetc(fd);
            if (c < 0) break;
            rom[n] = 8'(c);
            n++;
        end
        $fclose(fd);
        if (n == 0) $fatal(1, "ROM is empty");
        // Sizes that are not a power of two read as zeros above their end.
        begin
            int size = 1;
            while (size < n) size = size * 2;
            rom_mask = 22'(size - 1);
        end
        // HiROM if its header is the one whose checksum and complement agree
        hirom = $test$plusargs("HIROM") || (header_ok(32'hFFC0, n) && !header_ok(32'h7FC0, n));
        begin
            int base = hirom ? 32'hFFC0 : 32'h7FC0;
            int code = int'(rom[base + 32'h18]);
            sram_en = (code != 0) && (code <= 7);
            sram_mask = sram_en ? 17'((1024 << code) - 1) : 17'd0;
        end
        $display("snes_rom_tb: %s, %0d bytes, %s, SRAM %0d bytes, ROM latency %0d", path, n,
                 hirom ? "HiROM" : "LoROM", sram_en ? int'(sram_mask) + 1 : 0, cart_lat);
    endtask

    // A header whose checksum and its complement add up to $FFFF
    function automatic logic header_ok(input int base, input int n);
        logic [15:0] chk, cpl;
        if (base + 32'h20 > n) return 1'b0;
        cpl = {rom[base + 32'h1D], rom[base + 32'h1C]};
        chk = {rom[base + 32'h1F], rom[base + 32'h1E]};
        return (chk ^ cpl) == 16'hFFFF;
    endfunction

    initial begin
        string path;
        longint clocks = 0;
        longint max_clocks = 64'd4000000000;
        int max_report = 100;
        int failures = 0;
        int stall_clocks = 0;
        string last_progress = "";
        string progress;
        int press_clocks = 0;
        logic waiting = 1'b0;
        string frame_out;
        int frame_at = 0;
        int frame_every = 0;
        int picture_errors = 0;
        int probes = 0;

        if (!$value$plusargs("ROM=%s", path)) $fatal(1, "usage: +ROM=<path>");
        void'($value$plusargs("MAX_CLOCKS=%d", max_clocks));
        void'($value$plusargs("MAX_REPORT=%d", max_report));
        void'($value$plusargs("FRAME_EVERY=%d", frame_every));
        void'($value$plusargs("JOY1=%h", pad1_buttons));
        void'($value$plusargs("JOY1_FROM=%d", pad1_from));
        void'($value$plusargs("JOY1_TO=%d", pad1_to));
        void'($value$plusargs("CART_LAT=%d", cart_lat));
        void'($value$plusargs("MISS=%d", miss_pct));
        void'($value$plusargs("MISS_LAT=%d", miss_lat));
        begin
            int seed;
            if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        end
        if (miss_pct != 0) $display("cache-miss model: %0d%% of new ROM addresses wait %0d clocks", miss_pct, miss_lat);
        load_rom(path);

        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        if ($value$plusargs("FRAME_OUT=%s", frame_out) && $value$plusargs("FRAME_AT=%d", frame_at)) begin
            for (int i = 1; i <= frame_at; i++) begin
                @(posedge v[0]);                        // Lines pass; wait for the frame's end
                wait (v == 9'd230);
                wait (v == 9'd0);
                if (frame_every != 0 && (i % frame_every) == 0)
                    write_frame($sformatf("%s.%0d", frame_out, i));
            end
            write_frame(frame_out);
            $display("snes_rom_tb: frame %0d written, overrun %0d, INIDISP %02x, BGMODE %02x",
                     frame_at, overrun, ppu.r_regs[7:0], ppu.r_regs[8*5 +: 8]);
            if ($value$plusargs("PROBES=%d", probes)) begin
                for (int i = 0; i < probes; i++)
                    if (dut.r_wram[17'h40 + i] != 8'(8'hA0 + i))
                        $fatal(1, "snes_rom_tb: far read %0d got %02x, want %02x", i, dut.r_wram[17'h40 + i],
                               8'(8'hA0 + i));
                if (dut.r_wram[17'h4F] != 8'h5A)
                    $fatal(1, "snes_rom_tb: SRAM read back %02x, want 5a", dut.r_wram[17'h4F]);
                $display("snes_rom_tb: %0d far reads got their markers; SRAM reads back", probes);
            end
            $finish;
        end

        forever begin
            repeat (CLOCKS_PER_LINE) @(negedge clk);
            clocks += CLOCKS_PER_LINE;

            if (vram_text(ADR_STATUS, 7) == "Success") begin
                $display("snes_rom_tb: Success text, last test %s, %0d failures, %0d clocks",
                         vram_text(ADR_TEST_NUM, 4), failures, clocks);
                if (failures != 0) $fatal(1, "snes_rom_tb: %0d tests failed", failures);
                // The picture a frame later has to say the same.
                repeat (2) begin
                    wait (v == 9'd230);
                    wait (v == 9'd0);
                end
                picture_errors = picture_text_errors(ADR_STATUS, "Success");
                if (overrun) $fatal(1, "snes_rom_tb: a line did not finish in time");
                if (picture_errors != 0)
                    $fatal(1, "snes_rom_tb: picture differs from \"Success\" in %0d pixels", picture_errors);
                $display("snes_rom_tb: picture reads \"Success\", every pixel of the text");
                $finish;
            end
            if (vram_text(ADR_INVALID, 18) == "Invalid test order")
                $fatal(1, "snes_rom_tb: invalid test order after test %s",
                       vram_text(ADR_TEST_NUM, 4));

            // A failed test: report it, then press and release A to move on.
            if (vram_text(ADR_PRESS, 5) == "Press") begin
                if (!waiting) begin
                    waiting = 1'b1;
                    press_clocks = 0;
                    failures++;
                    if (failures <= max_report)
                        $display("FAIL test %s A=%s X=%s Y=%s P=%s S=%s",
                                 vram_text(ADR_TEST_NUM, 4), vram_text(ADR_REG_A, 4),
                                 vram_text(ADR_REG_X, 4), vram_text(ADR_REG_Y, 4),
                                 vram_text(ADR_REG_P, 2), vram_text(ADR_REG_S, 4));
                end
                press_clocks += CLOCKS_PER_LINE;
                joy_a = ((press_clocks / (PRESS_FRAMES * FRAME_CLOCKS)) % 2) == 0;
            end
            else begin
                waiting = 1'b0;
                joy_a = 1'b0;
            end

            if (vram_text(ADR_STATUS, 6) == "Failed")
                $fatal(1, "snes_rom_tb: test %s failed, A=%s X=%s Y=%s P=%s",
                       vram_text(ADR_TEST_NUM, 4), vram_text(ADR_REG_A, 2),
                       vram_text(ADR_REG_X, 2), vram_text(ADR_REG_Y, 2), vram_text(ADR_REG_P, 2));

            // Progress: the WRAM counter of cputest, the shown test number, or APU port traffic.
            progress = $sformatf("%02x%02x %s %08x %08x", dut.r_wram[17], dut.r_wram[16],
                                 vram_text(ADR_TEST_NUM, 4), apu_to, apu_from);
            if (progress != last_progress) begin
                last_progress = progress;
                stall_clocks = 0;
            end
            else stall_clocks += CLOCKS_PER_LINE;
            if (stall_clocks > STALL_FRAMES * FRAME_CLOCKS)
                $fatal(1, "snes_rom_tb: no progress at %s, PC %06x, APU PC %04x, %0d failures so far",
                       progress, dut.w_adr, apu.u_cpu.r_pc, failures);
            if (clocks >= max_clocks)
                $fatal(1, "snes_rom_tb: %0d clocks at %s, %0d failures so far",
                       clocks, progress, failures);
        end
    end
endmodule
`default_nettype wire
