`timescale 1ns/1ps
`default_nettype none

// Runs a third-party LoROM image on `snes` plus snes_ppu and snes_apu and reads the results
// from VRAM, as text in the layout of the gilyon/snes-tests ROMs (tilemap at word 0):
//   $0032 "Success" or "Failed"   $006E test number   $00A1 "Invalid test order"
//   $00A5/$00C5/$00E5/$0125 A/X/Y/S, $0105 P          $0341 "Press A for next tests..."
// At a cputest failure the bench presses A, so one run reports every failing test;
// spctest stops at its first failure.
// Plusargs: +ROM=<path> (required), +MAX_CLOCKS=<n>, +MAX_REPORT=<n>.
module snes_rom_tb;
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
    int rom_mask = 0;
    wire [23:0] cart_adr;
    wire [7:0] bbus_adr, wdat, ppu_dat;
    wire bbus_rd_stb, bbus_wr_stb, ppu_hit, vblank, hblank;
    wire [21:0] rom_adr = 22'({cart_adr[22:16], cart_adr[14:0]} & rom_mask);
    wire [31:0] apu_to, apu_from;
    wire [3:0] apu_wr;

    always #5 clk = ~clk;

    snes dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1({1'b0, joy_a}), .i_port2(2'b00),
        .i_overscan(1'b0), .i_cart_dat(rom[rom_adr]),
        .i_bbus_dat(ppu_hit ? ppu_dat : 8'h00), .i_abort_n(1'b1), .i_apu_from(apu_from),
        .o_cart_adr(cart_adr), .o_cart_rd(), .o_cart_wr(), .o_bbus_adr(bbus_adr),
        .o_bbus_rd(), .o_bbus_wr(), .o_bbus_rd_stb(bbus_rd_stb), .o_bbus_wr_stb(bbus_wr_stb),
        .o_wdat(wdat), .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(), .o_dot_tick(), .o_h(),
        .o_v(), .o_vblank(vblank), .o_hblank(hblank), .o_apu_to(apu_to), .o_apu_wr(apu_wr)
    );

    snes_apu apu (
        .i_clk(clk), .i_rst_n(rst_n), .i_apu_to(apu_to), .i_apu_wr(apu_wr), .o_apu_from(apu_from),
        .o_left(), .o_right(), .o_valid()
    );

    snes_ppu ppu (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(bbus_adr), .i_dat(wdat),
        .i_wr_stb(bbus_wr_stb), .i_rd_stb(bbus_rd_stb), .o_dat(ppu_dat), .o_hit(ppu_hit),
        .i_vblank(vblank), .i_hblank(hblank), .o_regs()
    );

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
        if (n == 0 || (n & (n - 1)) != 0) $fatal(1, "ROM size %0d is not a power of two", n);
        rom_mask = n - 1;
        $display("snes_rom_tb: %s, %0d bytes", path, n);
    endtask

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

        if (!$value$plusargs("ROM=%s", path)) $fatal(1, "usage: +ROM=<path>");
        void'($value$plusargs("MAX_CLOCKS=%d", max_clocks));
        void'($value$plusargs("MAX_REPORT=%d", max_report));
        load_rom(path);

        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        forever begin
            repeat (CLOCKS_PER_LINE) @(negedge clk);
            clocks += CLOCKS_PER_LINE;

            if (vram_text(ADR_STATUS, 7) == "Success") begin
                $display("snes_rom_tb: Success text, last test %s, %0d failures, %0d clocks",
                         vram_text(ADR_TEST_NUM, 4), failures, clocks);
                if (failures != 0) $fatal(1, "snes_rom_tb: %0d tests failed", failures);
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
