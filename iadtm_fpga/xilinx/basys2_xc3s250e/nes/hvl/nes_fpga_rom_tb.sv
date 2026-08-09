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
//   +reference_trace=path         expected 24-bit PC/opcode words for fetch parity
//   +reference_trace_entries=N    number of reference entries to compare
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
    wire [7:0]  vga_r;
    wire [7:0]  vga_g;
    wire [7:0]  vga_b;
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
        .i_clk      (clk),      .i_rstn     (rst_n),
        .o_leds     (leds),     .i_ckey     (ckey),
        .o_dig      (dig),      .o_seg      (seg),
        .o_beep     (beep),     .i_ir       (ir),
        .t_i2c_scl  (i2c_scl),  .t_i2c_sda  (i2c_sda),
        .t_scl      (scl),      .t_sda      (sda),
        .o_uart_txd (uart_txd), .i_uart_rxd (uart_rxd),
        .i_ps_clock (ps_clock), .i_ps_data  (ps_data),
        .o_vga_hsync(vga_hsync),.o_vga_vsync(vga_vsync),
        .o_vga_r    (vga_r),    .o_vga_g    (vga_g),    .o_vga_b    (vga_b),
        .o_lcd_rw   (lcd_rw),   .o_lcd_rs   (lcd_rs),
        .o_lcd_en   (lcd_en),   .o_lcd_d    (lcd_d),
        .o_sd_clk   (sd_clk),   .o_sd_cke   (sd_cke),
        .o_sd_cs_n  (sd_cs_n),  .o_sd_ras_n (sd_ras_n),
        .o_sd_cas_n (sd_cas_n), .o_sd_we_n  (sd_we_n),
        .o_sd_ldqm  (sd_ldqm),  .o_sd_udqm  (sd_udqm),
        .o_sd_bs    (sd_bs),    .o_sd_a     (sd_a),
        .t_sd_dq    (sd_dq)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;   // 50 MHz
    end

    // =========================================================================
    // Pixel-Capture BFM
    // =========================================================================
    reg [23:0] fb [0:V_VISIBLE-1][0:H_VISIBLE-1];  // {r[7:0],g[7:0],b[7:0]} per pixel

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
                    rv = fb[r][c][23:16];
                    gv = fb[r][c][15:8];
                    bv = fb[r][c][7:0];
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
    int        unique_fetch_count;
    integer    fetch_idx;
    reg        seen_this_fetch;
    reg [15:0] unique_fetch_addrs [0:63];
    reg [15:0] expected_reset_vector;
    reg [7:0]  rom_reset_lo_byte;
    reg [7:0]  rom_reset_hi_byte;
    reg [15:0] min_unique_fetches;
    reg        require_pc_progress;
    reg        require_ram_write_check;
    reg [15:0] expected_write_addr;
    reg [7:0]  expected_write_data;
    int        expected_write_hits;
    int        bus_write_count;
    int        min_fetches;
    int        min_bus_writes;
    reg [23:0] reference_trace [0:255];
    string     reference_trace_path;
    int        reference_trace_entries;
    int        reference_trace_count;
    int        sim_cycles;

    always @(posedge dut.w_cpu_clk) begin
        if (dut.w_cpu_sync) begin
            if (reference_trace_count < reference_trace_entries) begin
                if ({dut.w_cpu_adr, dut.w_cpu_dat_i} !== reference_trace[reference_trace_count])
                    $fatal(1, "FAIL: reference trace[%0d] expected PC/opcode %06h, got %04h/%02h",
                           reference_trace_count, reference_trace[reference_trace_count],
                           dut.w_cpu_adr, dut.w_cpu_dat_i);
                reference_trace_count = reference_trace_count + 1;
            end

            fetch_count = fetch_count + 1;
            if (first_fetch_addr_i < 0)
                first_fetch_addr_i = int'(dut.w_cpu_adr);
            if (dut.w_cpu_adr == expected_reset_vector)
                hit_entry_count = hit_entry_count + 1;

            seen_this_fetch = 1'b0;
            for (fetch_idx = 0; fetch_idx < unique_fetch_count; fetch_idx = fetch_idx + 1)
                if (unique_fetch_addrs[fetch_idx] == dut.w_cpu_adr)
                    seen_this_fetch = 1'b1;

            if (!seen_this_fetch && (unique_fetch_count < 64)) begin
                unique_fetch_addrs[unique_fetch_count] = dut.w_cpu_adr;
                unique_fetch_count = unique_fetch_count + 1;
            end

            if (fetch_count <= 16)
                $display("FETCH[%0d] adr=%04h data=%02h",
                         fetch_count, dut.w_cpu_adr, dut.w_cpu_dat_i);
        end

        if (!dut.w_cpu_rd_wr_n) begin
            bus_write_count = bus_write_count + 1;
            if ((dut.w_cpu_adr == expected_write_addr) && (dut.w_cpu_dat_o == expected_write_data))
                expected_write_hits = expected_write_hits + 1;
        end
    end

    // =========================================================================
    // Main stimulus + pass/fail
    // =========================================================================
    initial begin
        fetch_count           = 0;
        first_fetch_addr_i    = -1;
        hit_entry_count       = 0;
        unique_fetch_count    = 0;
        expected_reset_vector = 16'h8000;
        rom_reset_lo_byte     = 8'h00;
        rom_reset_hi_byte     = 8'h00;
        min_unique_fetches    = 16'd4;
        require_pc_progress   = 1'b0;
        require_ram_write_check = 1'b0;
        expected_write_addr   = 16'h0002;
        expected_write_data   = 8'h5A;
        expected_write_hits   = 0;
        bus_write_count       = 0;
        min_fetches           = 0;
        min_bus_writes        = 0;
        reference_trace_path  = "";
        reference_trace_entries = 0;
        reference_trace_count = 0;
        sim_cycles            = DEFAULT_CYCLES;
        bmp_path              = "sw/out/nes_frame.ppm";
        capture_frame         = 1;

        rst_n    = 1'b0;
        ckey     = 4'hF;
        ir       = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;

        for (fetch_idx = 0; fetch_idx < 64; fetch_idx = fetch_idx + 1)
            unique_fetch_addrs[fetch_idx] = 16'h0000;

        void'($value$plusargs("expected_reset_vector=%h", expected_reset_vector));
        void'($value$plusargs("sim_cycles=%d",     sim_cycles));
        void'($value$plusargs("bmp_file=%s",       bmp_path));
        void'($value$plusargs("capture_frame=%d",  capture_frame));
        void'($value$plusargs("min_unique_fetches=%d", min_unique_fetches));
        void'($value$plusargs("require_pc_progress=%d", require_pc_progress));
        void'($value$plusargs("require_ram_write_check=%d", require_ram_write_check));
        void'($value$plusargs("expected_write_addr=%h", expected_write_addr));
        void'($value$plusargs("expected_write_data=%h", expected_write_data));
        void'($value$plusargs("min_fetches=%d", min_fetches));
        void'($value$plusargs("min_bus_writes=%d", min_bus_writes));
        void'($value$plusargs("reference_trace_entries=%d", reference_trace_entries));

        if ($value$plusargs("reference_trace=%s", reference_trace_path)) begin
            if ((reference_trace_entries <= 0) || (reference_trace_entries > 256))
                $fatal(1, "FAIL: reference_trace_entries must be between 1 and 256");
            $readmemh(reference_trace_path, reference_trace);
        end else if (reference_trace_entries != 0) begin
            $fatal(1, "FAIL: reference_trace_entries requires reference_trace");
        end

        rom_reset_lo_byte = dut.u_nes_cpu_map.u_nes_prg_rom.f_prg_rom_byte(15'h7FFC);
        rom_reset_hi_byte = dut.u_nes_cpu_map.u_nes_prg_rom.f_prg_rom_byte(15'h7FFD);

        repeat (20) @(posedge clk);
        rst_n = 1'b1;

        repeat (sim_cycles) @(posedge clk);

        write_ppm(bmp_path);

        $display("NES ROM sim: fetch=%0d unique=%0d first=%04h hit=%0d vec=%04h vsync=%0d write_hits=%0d bus_writes=%0d trace=%0d/%0d",
                 fetch_count, unique_fetch_count, first_fetch_addr_i[15:0], hit_entry_count,
                 {rom_reset_hi_byte, rom_reset_lo_byte}, vsync_count, expected_write_hits,
                 bus_write_count, reference_trace_count, reference_trace_entries);

        if (fetch_count == 0 || first_fetch_addr_i < 0)
            $fatal(1, "FAIL: no CPU instruction fetches observed");

        if ({rom_reset_hi_byte, rom_reset_lo_byte} !== expected_reset_vector)
            $fatal(1, "FAIL: ROM vector %04h != expected %04h",
                   {rom_reset_hi_byte, rom_reset_lo_byte}, expected_reset_vector);

        if (first_fetch_addr_i[15:0] !== expected_reset_vector)
            $fatal(1, "FAIL: first fetch 0x%04h != reset vector 0x%04h",
                   first_fetch_addr_i[15:0], expected_reset_vector);

        if (require_pc_progress && (unique_fetch_count < min_unique_fetches))
            $fatal(1, "FAIL: PC progress too small (unique_fetch=%0d < min=%0d)",
                   unique_fetch_count, min_unique_fetches);

        if (require_ram_write_check && (expected_write_hits == 0))
            $fatal(1, "FAIL: expected write not observed (addr=%04h data=%02h)",
                   expected_write_addr, expected_write_data);

        if (fetch_count < min_fetches)
            $fatal(1, "FAIL: instruction fetch count too small (%0d < %0d)",
                   fetch_count, min_fetches);

        if (bus_write_count < min_bus_writes)
            $fatal(1, "FAIL: CPU write count too small (%0d < %0d)",
                   bus_write_count, min_bus_writes);

        if (reference_trace_count != reference_trace_entries)
            $fatal(1, "FAIL: reference trace incomplete (%0d/%0d)",
                   reference_trace_count, reference_trace_entries);

        if (vsync_count == 0)
            $fatal(1, "FAIL: no vsync pulses — VGA output not toggling");

        $display("PASS: entry point reached, enabled checks passed, VGA active, PPM written");
        $finish;
    end

endmodule

`default_nettype wire
