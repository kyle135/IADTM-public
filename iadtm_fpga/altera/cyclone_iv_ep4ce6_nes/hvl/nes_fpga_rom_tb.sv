`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// nes_fpga_rom_tb  –  NES FPGA simulation testbench with direct pixel capture.
//
// A Pixel-Capture BFM fills a framebuffer array by watching VGA hsync/vsync/
// RGB signals directly in simulation, then writes a binary PPM (P6) file at
// the end of the run.  No VCD dump is needed for video capture.
//
// Plusargs:
//   +expected_reset_vector=XXXX   hex reset vector to verify
//   +sim_cycles=N                 number of board clock cycles to run
//   +bmp_file=path/to/out.ppm     PPM output path (default sw/out/nes_frame.ppm)
//   +capture_frame=N              1-based vsync frame to capture (default 1)
// ============================================================================

module nes_fpga_rom_tb;

    localparam int H_VISIBLE      = 640;
    localparam int V_VISIBLE      = 480;
    localparam int DEFAULT_CYCLES = 200000;

    // DUT ports
    reg         clk;
    reg         rst_n;
    wire [3:0]  leds;
    reg  [3:0]  ckey;
    wire [3:0]  dig;
    wire [7:0]  seg;
    wire        beep;
    reg         ir;
    tri         i2c_scl;
    tri         i2c_sda;
    tri         scl;
    tri         sda;
    wire        uart_txd;
    reg         uart_rxd;
    reg         ps_clock;
    reg         ps_data;
    wire        vga_hsync;
    wire        vga_vsync;
    wire        vga_r;
    wire        vga_g;
    wire        vga_b;
    wire        lcd_rw;
    wire        lcd_rs;
    wire        lcd_en;
    wire [7:0]  lcd_d;
    wire        sd_clk;
    wire        sd_cke;
    wire        sd_cs_n;
    wire        sd_ras_n;
    wire        sd_cas_n;
    wire        sd_we_n;
    wire        sd_ldqm;
    wire        sd_udqm;
    wire [1:0]  sd_bs;
    wire [11:0] sd_a;
    tri  [15:0] sd_dq;

    fpga_top dut (
        .clk      (clk),      .rst_n    (rst_n),
        .leds     (leds),     .ckey     (ckey),
        .dig      (dig),      .seg      (seg),
        .beep     (beep),     .ir       (ir),
        .i2c_scl  (i2c_scl),  .i2c_sda  (i2c_sda),
        .scl      (scl),      .sda      (sda),
        .uart_txd (uart_txd), .uart_rxd (uart_rxd),
        .ps_clock (ps_clock), .ps_data  (ps_data),
        .vga_hsync(vga_hsync),.vga_vsync(vga_vsync),
        .vga_r    (vga_r),    .vga_g    (vga_g),    .vga_b    (vga_b),
        .lcd_rw   (lcd_rw),   .lcd_rs   (lcd_rs),
        .lcd_en   (lcd_en),   .lcd_d    (lcd_d),
        .sd_clk   (sd_clk),   .sd_cke   (sd_cke),
        .sd_cs_n  (sd_cs_n),  .sd_ras_n (sd_ras_n),
        .sd_cas_n (sd_cas_n), .sd_we_n  (sd_we_n),
        .sd_ldqm  (sd_ldqm),  .sd_udqm  (sd_udqm),
        .sd_bs    (sd_bs),    .sd_a     (sd_a),
        .sd_dq    (sd_dq)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;   // 50 MHz
    end

    // =========================================================================
    // Pixel-Capture BFM
    // =========================================================================
    reg [2:0]  fb [0:V_VISIBLE-1][0:H_VISIBLE-1];  // {r,g,b} per pixel

    string  bmp_path;
    int     capture_frame;
    int     vsync_count;
    int     bfm_col;
    int     bfm_row;
    bit     bfm_capturing;
    bit     frame_done;
    bit     bfm_prev_vsync;
    bit     bfm_prev_hsync;
    bit     bfm_prev_pixclk;

    always @(posedge clk) begin : PIXEL_BFM
        automatic bit pix_rising;
        pix_rising      = (dut.w_cpu_clk === 1'b1) && (bfm_prev_pixclk === 1'b0);
        bfm_prev_pixclk = dut.w_cpu_clk;

        if (!rst_n) begin
            vsync_count    = 0;
            bfm_col        = 0;
            bfm_row        = 0;
            bfm_capturing  = 1'b0;
            frame_done     = 1'b0;
            bfm_prev_vsync = 1'b0;
            bfm_prev_hsync = 1'b0;
        end

        if (!frame_done) begin
            // vsync falling edge → frame boundary
            if (bfm_prev_vsync === 1'b1 && vga_vsync === 1'b0) begin
                vsync_count = vsync_count + 1;
                if (vsync_count == capture_frame) begin
                    bfm_capturing = 1'b1;
                    bfm_row       = 0;
                    bfm_col       = 0;
                end else if (bfm_capturing) begin
                    frame_done    = 1'b1;
                    bfm_capturing = 1'b0;
                end
            end
            bfm_prev_vsync = vga_vsync;

            // hsync falling edge → end of scanline
            if (bfm_prev_hsync === 1'b1 && vga_hsync === 1'b0) begin
                if (bfm_capturing) begin
                    bfm_col = 0;
                    if (bfm_row < V_VISIBLE - 1)
                        bfm_row = bfm_row + 1;
                end
            end
            bfm_prev_hsync = vga_hsync;

            // sample pixel on each pixel-clock rising edge
            if (bfm_capturing && pix_rising) begin
                if ((bfm_row < V_VISIBLE) && (bfm_col < H_VISIBLE))
                    fb[bfm_row][bfm_col] = {vga_r, vga_g, vga_b};
                bfm_col = bfm_col + 1;
            end
        end
    end : PIXEL_BFM

    task automatic write_ppm(input string path);
        integer fd, r, c;
        reg [7:0] rv, gv, bv;
        begin
            fd = $fopen(path, "wb");
            if (fd == 0) begin
                $display("ERROR: cannot open PPM file: %s", path);
                return;
            end
            $fwrite(fd, "P6\n%0d %0d\n255\n", H_VISIBLE, V_VISIBLE);
            for (r = 0; r < V_VISIBLE; r = r + 1)
                for (c = 0; c < H_VISIBLE; c = c + 1) begin
                    rv = fb[r][c][2] ? 8'hFF : 8'h00;
                    gv = fb[r][c][1] ? 8'hFF : 8'h00;
                    bv = fb[r][c][0] ? 8'hFF : 8'h00;
                    $fwrite(fd, "%c%c%c", rv, gv, bv);
                end
            $fclose(fd);
            $display("INFO: PPM written → %s  (%0d×%0d, vsync_count=%0d)",
                     path, H_VISIBLE, V_VISIBLE, vsync_count);
        end
    endtask

    // =========================================================================
    // ROM / reset-vector scoreboard
    // =========================================================================
    int        fetch_count;
    int        first_fetch_addr_i;
    int        hit_entry_count;
    reg [15:0] expected_reset_vector;
    reg [7:0]  rom_reset_lo_byte;
    reg [7:0]  rom_reset_hi_byte;
    int        sim_cycles;

    always @(posedge dut.w_cpu_clk) begin
        if (dut.w_cpu_sync) begin
            fetch_count = fetch_count + 1;
            if (first_fetch_addr_i < 0)
                first_fetch_addr_i = int'(dut.w_cpu_adr);
            if (dut.w_cpu_adr == expected_reset_vector)
                hit_entry_count = hit_entry_count + 1;
            if (fetch_count <= 16)
                $display("FETCH[%0d] adr=%04h data=%02h",
                         fetch_count, dut.w_cpu_adr, dut.w_cpu_dat_i);
        end
    end

    // =========================================================================
    // Main stimulus + pass/fail
    // =========================================================================
    initial begin
        fetch_count           = 0;
        first_fetch_addr_i    = -1;
        hit_entry_count       = 0;
        expected_reset_vector = 16'h8000;
        rom_reset_lo_byte     = 8'h00;
        rom_reset_hi_byte     = 8'h00;
        sim_cycles            = DEFAULT_CYCLES;
        bmp_path              = "sw/out/nes_frame.ppm";
        capture_frame         = 1;

        rst_n    = 1'b0;
        ckey     = 4'hF;
        ir       = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;

        void'($value$plusargs("expected_reset_vector=%h", expected_reset_vector));
        void'($value$plusargs("sim_cycles=%d",     sim_cycles));
        void'($value$plusargs("bmp_file=%s",       bmp_path));
        void'($value$plusargs("capture_frame=%d",  capture_frame));

        rom_reset_lo_byte = dut.u_nes_cpu_map.f_prg_rom_byte(15'h7FFC);
        rom_reset_hi_byte = dut.u_nes_cpu_map.f_prg_rom_byte(15'h7FFD);

        repeat (20) @(posedge clk);
        rst_n = 1'b1;

        repeat (sim_cycles) @(posedge clk);

        write_ppm(bmp_path);

        $display("NES ROM sim: fetch=%0d first=%04h hit=%0d vec=%04h vsync=%0d",
                 fetch_count, first_fetch_addr_i[15:0], hit_entry_count,
                 {rom_reset_hi_byte, rom_reset_lo_byte}, vsync_count);

        if (fetch_count == 0 || first_fetch_addr_i < 0)
            $fatal(1, "FAIL: no CPU instruction fetches observed");

        if ({rom_reset_hi_byte, rom_reset_lo_byte} !== expected_reset_vector)
            $fatal(1, "FAIL: ROM vector %04h != expected %04h",
                   {rom_reset_hi_byte, rom_reset_lo_byte}, expected_reset_vector);

        if (first_fetch_addr_i[15:0] !== expected_reset_vector)
            $fatal(1, "FAIL: first fetch 0x%04h != reset vector 0x%04h",
                   first_fetch_addr_i[15:0], expected_reset_vector);

        if (vsync_count == 0)
            $fatal(1, "FAIL: no vsync pulses — VGA output not toggling");

        $display("PASS: entry point reached, VGA active, PPM written");
        $finish;
    end

endmodule

`default_nettype wire
