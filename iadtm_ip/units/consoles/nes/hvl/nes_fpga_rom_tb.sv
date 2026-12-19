// Author: Kyle D. Gilsdorf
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
//   +golden_state_trace=path      expected 64-bit {pc,opcode,dot,scanline,nmi_edges,irq_edges} words (Gate W)
//   +golden_state_trace_entries=N number of golden-state entries to compare
//   +record_golden_state_trace=path  write observed golden-state words instead of comparing (Gate W regen)
//   +expected_frame_crc32=XXXXXXXX   expected CRC-32 of the captured frame (Gate W)
//   +fb_file=<path>              NES_FRAME_BUFFER builds: write the last whole frame the
//                                renderer gave its frame buffer, 256x240 palette indices
//                                (a PGM with maximum value 63)
//   +expected_fb_crc32=XXXXXXXX  ... and its expected CRC-32
//   +expected_nmi_edges=N             expected count of NMI assertions during the run (Gate W)
//   +expected_irq_edges=N             expected count of IRQ assertions during the run (Gate W)
//   +event_trace=path                 golden system event trace to compare, CPU cycle by CPU cycle (Gate W)
//   +record_event_trace=path          write the observed event trace instead of comparing (Gate W regen)
//   +event_trace_min_adr=XXXX         lowest CPU write address logged as an event (default 2000)
//   +debug_bus_from=N +debug_bus_to=M print every CPU bus cycle in that CPU-cycle window
//   +public_rom=PROTOCOL              Gate X: run a public test ROM and judge its result
//                                     (6000, f8, screen or nestest; see GATE_X below)
//   +nestest_log=path                 nestest expected states (nestest_log_to_hex.py output)
//                                     (needs +event_trace or +record_event_trace)
// ============================================================================

module nes_fpga_rom_tb;

    localparam int H_VISIBLE      = 640;
    localparam int V_VISIBLE      = 480;
    localparam int DEFAULT_CYCLES = 200000;

    // DUT ports
    reg         clk;
    reg         rst_n;
    reg         btn1_a_n, btn1_b_n, btn1_sel_n, btn1_start_n;
    reg         btn1_up_n, btn1_down_n, btn1_left_n, btn1_right_n;
    reg         btn2_a_n, btn2_b_n, btn2_sel_n, btn2_start_n;
    reg         btn2_up_n, btn2_down_n, btn2_left_n, btn2_right_n;
    wire        beep;
    wire        vga_hsync;
    wire        vga_vsync;
    wire [7:0]  vga_r;
    wire [7:0]  vga_g;
    wire [7:0]  vga_b;

    nes dut (
        .i_clk           (clk),           .i_rst_n         (rst_n),
        .i_btn1_a_n      (btn1_a_n),      .i_btn1_b_n      (btn1_b_n),
        .i_btn1_sel_n    (btn1_sel_n),    .i_btn1_start_n  (btn1_start_n),
        .i_btn1_up_n     (btn1_up_n),     .i_btn1_down_n   (btn1_down_n),
        .i_btn1_left_n   (btn1_left_n),   .i_btn1_right_n  (btn1_right_n),
        .i_btn2_a_n      (btn2_a_n),      .i_btn2_b_n      (btn2_b_n),
        .i_btn2_sel_n    (btn2_sel_n),    .i_btn2_start_n  (btn2_start_n),
        .i_btn2_up_n     (btn2_up_n),     .i_btn2_down_n   (btn2_down_n),
        .i_btn2_left_n   (btn2_left_n),   .i_btn2_right_n  (btn2_right_n),
        .o_beep          (beep),
        .o_vga_hsync     (vga_hsync),     .o_vga_vsync     (vga_vsync),
        .o_vga_r         (vga_r),         .o_vga_g         (vga_g),
        .o_vga_b         (vga_b)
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
        pix_rising      = (dut.w_sys_clk === 1'b1) && (bfm_prev_pixclk === 1'b0);
        bfm_prev_pixclk = dut.w_sys_clk;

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

    // Gate W: CRC-32 (poly 0xEDB88320) over one byte, used to fingerprint the captured frame.
    function automatic bit [31:0] crc32_update(input bit [31:0] crc, input bit [7:0] data_byte);
        bit [31:0] c;
        integer    k;
        begin
            c = crc ^ {24'h0, data_byte};
            for (k = 0; k < 8; k = k + 1)
                c = c[0] ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
            crc32_update = c;
        end
    endfunction

`ifdef NES_FRAME_BUFFER
    // The renderer's frame-buffer output: the frame being drawn and the last whole one.
    logic [7:0] fb_draw [0:61439];
    logic [7:0] fb_last [0:61439];
    int         fb_frames = 0;
    always @(posedge dut.w_sys_clk) if (dut.o_fb_we) begin
        fb_draw[{dut.o_fb_y, dut.o_fb_x}] = {2'b00, dut.o_fb_idx};
        if ((dut.o_fb_x == 8'd255) && (dut.o_fb_y == 8'd239)) begin
            fb_last   = fb_draw;
            fb_frames = fb_frames + 1;
        end
    end

    task automatic finish_frame_buffer();
        string     path;
        bit [31:0] expected;
        bit [31:0] crc = 32'hFFFFFFFF;
        int        fd;
        for (int i = 0; i < 61440; i++)
            crc = crc32_update(crc, fb_last[i]);
        crc = ~crc;
        $display("INFO: frame buffer: %0d whole frames, the last with fb_crc32=%08h", fb_frames, crc);
        if ($value$plusargs("fb_file=%s", path)) begin
            fd = $fopen(path, "wb");
            $fwrite(fd, "P5\n256 240\n63\n");
            for (int i = 0; i < 61440; i++)
                $fwrite(fd, "%c", fb_last[i]);
            $fclose(fd);
        end
        if ($value$plusargs("expected_fb_crc32=%h", expected) && ((fb_frames == 0) || (crc !== expected)))
            $fatal(1, "FAIL: frame buffer CRC32 mismatch: expected %08h, got %08h", expected, crc);
    endtask
`endif

    function automatic bit [31:0] frame_crc32();
        bit [31:0] crc;
        integer    r, c;
        begin
            crc = 32'hFFFFFFFF;
            for (r = 0; r < V_VISIBLE; r = r + 1)
                for (c = 0; c < H_VISIBLE; c = c + 1) begin
                    crc = crc32_update(crc, fb[r][c][23:16]);
                    crc = crc32_update(crc, fb[r][c][15:8]);
                    crc = crc32_update(crc, fb[r][c][7:0]);
                end
            frame_crc32 = crc ^ 32'hFFFFFFFF;
        end
    endfunction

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
    reg [15:0] expected_irq_vector;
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
    longint    sim_cycles;                 // 64-bit: long public-ROM runs exceed 2^31 board cycles
    reg        require_mapper4_integration;
    reg [4:0]  mapper4_milestones;
    reg        mapper4_active_seen;
    reg        mapper4_chr_mode0_seen;
    reg        mapper4_chr_mode1_seen;
    reg        mapper4_irq_seen;
    reg        mapper4_irq_fetch_seen;
    reg        mapper4_irq_ack_seen;
    reg        mapper4_irq_ack_pending;
    reg [7:0]  mapper4_prg_reads_seen;
    reg        mapper4_prg_mode1_started;

    // Gate W: NMI/IRQ assertion-edge counters and the golden system-state trace.
    reg        gate_w_prev_nmi_n;
    reg        gate_w_prev_irq_n;
    reg [15:0] nmi_edge_count;
    reg [15:0] irq_edge_count;
    reg [63:0] golden_state_trace [0:255];
    string     golden_state_trace_path;
    int        golden_state_trace_entries;
    int        golden_state_trace_count;
    string     record_golden_state_path;
    bit        record_golden_state_enabled;
    integer    record_golden_state_fd;
    reg [31:0] expected_frame_crc32;
    bit        have_expected_frame_crc32;
    reg [15:0] expected_nmi_edges;
    bit        have_expected_nmi_edges;
    reg [15:0] expected_irq_edges;
    bit        have_expected_irq_edges;
    reg [31:0] computed_frame_crc32;

    always @(posedge clk) begin : GATE_W_EDGE_COUNTERS
        if (!rst_n) begin
            gate_w_prev_nmi_n = 1'b1;
            gate_w_prev_irq_n = 1'b1;
            nmi_edge_count    = 16'h0000;
            irq_edge_count    = 16'h0000;
        end else begin
            if (gate_w_prev_nmi_n === 1'b1 && dut.w_cpu_nmi_n === 1'b0)
                nmi_edge_count = nmi_edge_count + 16'd1;
            if (gate_w_prev_irq_n === 1'b1 && dut.w_cpu_irq_n === 1'b0)
                irq_edge_count = irq_edge_count + 16'd1;
            gate_w_prev_nmi_n = dut.w_cpu_nmi_n;
            gate_w_prev_irq_n = dut.w_cpu_irq_n;
        end
    end : GATE_W_EDGE_COUNTERS

    // Gate W: system event trace. One 160-bit word per CPU cycle on which
    // something outside the CPU and work RAM is touched or changes: a CPU write
    // at or above event_trace_min_adr (PPU, APU, joypad, cartridge registers),
    // a read of a PPU or APU/joypad register that returns a different value
    // from the last read of that register (so a $2002 polling loop logs each
    // change of the status, not every poll), a change of the cartridge's
    // mapper state (MMC3 CHR banks, CHR mode, mirroring, active), or a change
    // of the CPU's NMI or IRQ line.
    //   [159:128] CPU cycle since reset     [127:96] instruction fetches so far
    //   [ 95: 80] CPU address               [ 79: 72] 01 write, 02 read, 00 state change
    //   [ 71: 64] data written or read (or 00)      [ 63: 56] {3'b0, active, chr_2k_mode, mirror[1:0], 1'b0}
    //   [ 55: 48] {6'b0, nmi_n, irq_n}      [ 47:  0] CHR bank registers 0-5
    // Compared word by word against a golden file; the first mismatch names the
    // CPU cycle, so a divergence is located even when the run's end state
    // (milestones, frame CRC) only says that something went wrong.
    typedef logic [159:0] event_word_t;
    event_word_t event_golden [$];
    string       event_trace_path;
    string       record_event_trace_path;
    bit          event_trace_compare;
    bit          event_trace_record;
    bit          public_enabled;               // Gate X public-ROM mode (declared before GATE_W_EVENT_TRACE uses it)
    integer      event_trace_fd;
    int          event_trace_count;
    reg [15:0]   event_trace_min_adr;
    // Start at zero: GATE_W_EVENT_TRACE clears these only on a CPU clock edge during
    // reset, and the CPU clock is held low through the bench's 20-cycle power-on reset,
    // so a 4-state simulator would otherwise count from X.
    reg [31:0]   event_cpu_cycle   = 32'd0;
    reg [31:0]   event_fetch_count = 32'd0;
    reg [63:0]   event_prev_state;
    bit          event_prev_valid;
    reg [7:0]    event_last_read [0:63];
    int          debug_bus_from;
    int          debug_bus_to;
    bit          event_last_read_valid [0:63];

    function automatic logic [63:0] event_state();
        return {3'b000, dut.w_cart_mapper4_active, dut.w_cart_mapper4_chr_2k_mode,
                dut.w_cart_mirror_mode, 1'b0,
                6'b000000, dut.w_cpu_nmi_n, dut.w_cpu_irq_n,
                dut.w_cart_mapper4_chr_bank0_2k, dut.w_cart_mapper4_chr_bank1_2k,
                dut.w_cart_mapper4_chr_bank2_1k, dut.w_cart_mapper4_chr_bank3_1k,
                dut.w_cart_mapper4_chr_bank4_1k, dut.w_cart_mapper4_chr_bank5_1k};
    endfunction

    task automatic event_emit(input event_word_t word);
        if (event_trace_record) begin
            $fwrite(event_trace_fd, "%040h\n", word);
        end else if (event_trace_compare) begin
            if (event_trace_count >= event_golden.size())
                $fatal(1, "FAIL: event trace[%0d] at CPU cycle %0d: unexpected event %040h; the golden trace ends after %0d events",
                       event_trace_count, word[159:128], word, event_golden.size());
            if (word !== event_golden[event_trace_count])
                $fatal(1, "FAIL: event trace[%0d] first diverges at CPU cycle %0d (golden cycle %0d)\n  expected %040h\n  actual   %040h\n  fields: fetches %0d/%0d adr %04h/%04h wr %0d/%0d data %02h/%02h mapper %02h/%02h nmi_irq %02h/%02h chr %012h/%012h (expected/actual)",
                       event_trace_count, word[159:128], event_golden[event_trace_count][159:128],
                       event_golden[event_trace_count], word,
                       event_golden[event_trace_count][127:96], word[127:96],
                       event_golden[event_trace_count][95:80], word[95:80],
                       event_golden[event_trace_count][79:72], word[79:72],
                       event_golden[event_trace_count][71:64], word[71:64],
                       event_golden[event_trace_count][63:56], word[63:56],
                       event_golden[event_trace_count][55:48], word[55:48],
                       event_golden[event_trace_count][47:0], word[47:0]);
        end
        event_trace_count = event_trace_count + 1;
    endtask

    always @(posedge dut.w_cpu_clk) begin : GATE_W_EVENT_TRACE
        automatic logic [63:0] state;
        automatic int          io_index;
        if (!rst_n) begin
            event_cpu_cycle   = 32'd0;
            event_fetch_count = 32'd0;
            event_prev_valid  = 1'b0;
            for (int i = 0; i < 64; i++) event_last_read_valid[i] = 1'b0;
        end else if (event_trace_record || event_trace_compare || public_enabled) begin
            state = event_state();
            // PPU registers $2000-$3FFF (eight, mirrored) and $4000-$401F.
            io_index = -1;
            if ((dut.w_cpu_adr >= 16'h2000) && (dut.w_cpu_adr < 16'h4000))
                io_index = int'(dut.w_cpu_adr[2:0]);
            else if ((dut.w_cpu_adr >= 16'h4000) && (dut.w_cpu_adr < 16'h4020))
                io_index = 32 + int'(dut.w_cpu_adr[4:0]);
            if (dut.w_cpu_adr < event_trace_min_adr)
                io_index = -1;
            if (!dut.w_cpu_rd_wr_n && (dut.w_cpu_adr >= event_trace_min_adr))
                event_emit({event_cpu_cycle, event_fetch_count, dut.w_cpu_adr, 8'h01, dut.w_cpu_dat_o, state});
            else if (dut.w_cpu_rd_wr_n && (io_index >= 0) &&
                     (!event_last_read_valid[io_index] || (event_last_read[io_index] !== dut.w_cpu_dat_i))) begin
                event_emit({event_cpu_cycle, event_fetch_count, dut.w_cpu_adr, 8'h02, dut.w_cpu_dat_i, state});
                event_last_read[io_index]       = dut.w_cpu_dat_i;
                event_last_read_valid[io_index] = 1'b1;
            end else if (!event_prev_valid || (state !== event_prev_state))
                event_emit({event_cpu_cycle, event_fetch_count, dut.w_cpu_adr, 8'h00, 8'h00, state});
            event_prev_state = state;
            event_prev_valid = 1'b1;
            if ((int'(event_cpu_cycle) >= debug_bus_from) && (int'(event_cpu_cycle) <= debug_bus_to))
                $display("BUS %0d %s adr=%04h %s %02h nmi_n=%0b irq_n=%0b",
                         event_cpu_cycle, dut.w_cpu_sync ? "SYNC" : "    ", dut.w_cpu_adr,
                         dut.w_cpu_rd_wr_n ? "rd" : "WR",
                         dut.w_cpu_rd_wr_n ? dut.w_cpu_dat_i : dut.w_cpu_dat_o,
                         dut.w_cpu_nmi_n, dut.w_cpu_irq_n);
            if (dut.w_cpu_sync)
                event_fetch_count = event_fetch_count + 32'd1;
            event_cpu_cycle = event_cpu_cycle + 32'd1;
        end
    end : GATE_W_EVENT_TRACE

    // Gate Y: the 2A03 runs one cycle per three 2C02 dots. Every system run checks that
    // exactly three dot ticks fall between consecutive CPU clock edges (BUG-063: there
    // were 0.215).
    int dots_per_cpu_cycle;
    int cpu_cycles_checked;
    initial begin
        dots_per_cpu_cycle = -1;
        cpu_cycles_checked = 0;
    end
    always @(posedge dut.w_sys_clk)
        if (!dut.w_sys_rst_n || !dut.w_cpu_rst_n)
            dots_per_cpu_cycle = -1;
        else if (dut.w_ppu_tick && (dots_per_cpu_cycle >= 0))
            dots_per_cpu_cycle = dots_per_cpu_cycle + 1;
    always @(posedge dut.w_cpu_clk) begin
        if (!dut.w_cpu_rst_n || !dut.w_sys_rst_n) begin
            dots_per_cpu_cycle = -1;            // a reset (the bench presses it): count afresh
        end else begin
            if ((dots_per_cpu_cycle >= 0) && (dots_per_cpu_cycle != 3))
                $fatal(1, "FAIL: %0d PPU dots in CPU cycle %0d, expected 3",
                       dots_per_cpu_cycle, cpu_cycles_checked);
            if (dots_per_cpu_cycle >= 0)
                cpu_cycles_checked = cpu_cycles_checked + 1;
            dots_per_cpu_cycle = 0;
        end
    end

    always @(posedge dut.w_cpu_clk) begin
        if (require_mapper4_integration && mapper4_irq_ack_pending) begin
            if (!dut.w_cpu_irq_n)
                $fatal(1, "FAIL: MMC3 IRQ did not deassert one cycle after $E000 acknowledge");
            mapper4_irq_ack_pending = 1'b0;
        end

        if (dut.w_cart_mapper4_active)
            mapper4_active_seen = 1'b1;

        if (dut.w_cart_mapper4_active &&
            (dut.w_cart_mapper4_chr_bank0_2k == 8'h00) &&
            (dut.w_cart_mapper4_chr_bank1_2k == 8'h02) &&
            (dut.w_cart_mapper4_chr_bank2_1k == 8'h04) &&
            (dut.w_cart_mapper4_chr_bank3_1k == 8'h05) &&
            (dut.w_cart_mapper4_chr_bank4_1k == 8'h06) &&
            (dut.w_cart_mapper4_chr_bank5_1k == 8'h07) &&
            (dut.w_cart_mirror_mode == 2'b01)) begin
            if (dut.w_cart_mapper4_chr_2k_mode)
                mapper4_chr_mode1_seen = 1'b1;
            else
                mapper4_chr_mode0_seen = 1'b1;
        end

        if (!dut.w_cpu_irq_n)
            mapper4_irq_seen = 1'b1;

        if (dut.w_cpu_sync) begin
            if (dut.w_cpu_adr == expected_irq_vector)
                mapper4_irq_fetch_seen = 1'b1;

            if (reference_trace_count < reference_trace_entries) begin
                if ({dut.w_cpu_adr, dut.w_cpu_dat_i} !== reference_trace[reference_trace_count])
                    $fatal(1, "FAIL: reference trace[%0d] expected PC/opcode %06h, got %04h/%02h",
                           reference_trace_count, reference_trace[reference_trace_count],
                           dut.w_cpu_adr, dut.w_cpu_dat_i);
                reference_trace_count = reference_trace_count + 1;
            end

            // Gate W: golden-state trace covers PC/opcode plus PPU dot/scanline and NMI/IRQ edge counts.
            begin : GATE_W_TRACE
                automatic reg [63:0] gate_w_word;
                gate_w_word = {dut.w_cpu_adr, dut.w_cpu_dat_i, dut.w_ppu_dot, dut.w_ppu_scanline,
                               nmi_edge_count[7:0], irq_edge_count[7:0], 6'h00};
                if (golden_state_trace_count < golden_state_trace_entries) begin
                    if (gate_w_word !== golden_state_trace[golden_state_trace_count])
                        $fatal(1, "FAIL: golden state trace[%0d] expected %016h, got %016h (pc=%04h op=%02h dot=%0d scan=%0d nmi=%0d irq=%0d)",
                               golden_state_trace_count, golden_state_trace[golden_state_trace_count], gate_w_word,
                               dut.w_cpu_adr, dut.w_cpu_dat_i, dut.w_ppu_dot, dut.w_ppu_scanline,
                               nmi_edge_count[7:0], irq_edge_count[7:0]);
                    golden_state_trace_count = golden_state_trace_count + 1;
                end else if (record_golden_state_enabled && (record_golden_state_fd != 0) &&
                             (golden_state_trace_count < 256)) begin
                    $fwrite(record_golden_state_fd, "%016h\n", gate_w_word);
                    golden_state_trace_count = golden_state_trace_count + 1;
                end
            end : GATE_W_TRACE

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
            if ((dut.w_cpu_adr == 16'h8000) && (dut.w_cpu_dat_o == 8'h46))
                mapper4_prg_mode1_started = 1'b1;
            if ((dut.w_cpu_adr == expected_write_addr) && (dut.w_cpu_dat_o == expected_write_data))
                expected_write_hits = expected_write_hits + 1;

            unique case ({dut.w_cpu_adr, dut.w_cpu_dat_o})
                24'h000240: mapper4_milestones[0] = 1'b1;
                24'h000341: mapper4_milestones[1] = 1'b1;
                24'h000442: mapper4_milestones[2] = 1'b1;
                24'h000543: mapper4_milestones[3] = 1'b1;
                24'h000644: mapper4_milestones[4] = 1'b1;
                24'h000FEE: if (require_mapper4_integration)
                                $fatal(1, "FAIL: MMC3 Gate R ROM reported a bank-window mismatch");
                default: begin
                end
            endcase

            if (mapper4_irq_seen && (dut.w_cpu_adr == 16'hE000))
                mapper4_irq_ack_seen = 1'b1;
            if (mapper4_irq_seen && (dut.w_cpu_adr == 16'hE000))
                mapper4_irq_ack_pending = 1'b1;
        end else if (require_mapper4_integration) begin
            case ({dut.w_cpu_adr, dut.w_cpu_dat_i})
                24'h8000B1: mapper4_prg_reads_seen[0] = 1'b1;
                24'hC000B2: mapper4_prg_reads_seen[2] = 1'b1;
                24'h8000B2: mapper4_prg_reads_seen[4] = 1'b1;
                24'hC000B1: mapper4_prg_reads_seen[6] = 1'b1;
                24'hA000B0: mapper4_prg_reads_seen[mapper4_prg_mode1_started ? 5 : 1] = 1'b1;
                24'hE000B3: mapper4_prg_reads_seen[mapper4_prg_mode1_started ? 7 : 3] = 1'b1;
                default: begin
                end
            endcase
        end
    end


    // =========================================================================
    // GATE_X: public test ROMs (+public_rom=PROTOCOL)
    // =========================================================================
    // The run ends when the ROM reports, and the verdict follows PROTOCOL:
    //   6000     blargg's newer shell: $6001-$6003 = DE B0 61, text from
    //            $6004, and a status byte at $6000 ($80 running, $81 press
    //            reset, below $80 the result: 0 passes).
    //   f8       blargg's 2005 shell: the result code is zero-page $F8 (1
    //            passes) when the ROM reaches its final loop.
    //   screen   the nametable text (blargg's console writes ASCII as tiles)
    //            says "PASSED" and not "FAIL" when the ROM reaches its final
    //            loop.
    //   screen_end  blargg's 2011 shell (dmc_dma_during_read4, read_joy3): its
    //            exit beeps the result in a loop, so it never reaches a final
    //            loop; the ROM runs its whole frame budget and the screen must
    //            then say "PASSED" and not "FAIL".
    //   code01   blargg's 2005 PPU and APU tests print only a result code;
    //            the screen shows "$01" (all passed) at the final loop.
    //   nestest  every instruction fetch matches nestest.log's PC, A, X, Y,
    //            P and SP through the whole log (the unofficial-opcode section
    //            included), and its CPU cycle count; zero page $02 and $03 end
    //            at 0. P is compared
    //            without bits 4 and 5: a 6502 has no flip-flops there (PHP and
    //            BRK push 1 in bit 4, IRQ and NMI 0; bit 5 is always 1) and
    //            the log shows 0 and 1, while this core's register keeps what
    //            PLP or RTI pulled.
    // The final loop is a JMP to itself fetched three times running with the
    // I flag set and PPUCTRL bit 7 clear, which is how these shells stop; a
    // JMP-to-self that waits for an interrupt does not count. Every run
    // prints all the evidence (status, text, $F8, screen) whatever PROTOCOL
    // is, so a log shows what the ROM reported. public_enabled is declared with
    // the event-trace state above.
    string       public_protocol;
    reg  [7:0]   blargg_sig [0:2];
    reg  [7:0]   blargg_status;
    bit          blargg_status_seen;
    reg  [7:0]   blargg_text [0:1023];
    int          blargg_text_len;
    int          public_resets;
    bit          public_reset_pending;
    reg  [15:0]  public_prev_pc;
    reg  [7:0]   public_prev_op;
    int          public_self_loops;
    bit          public_done;
    // nestest
    typedef struct packed { logic [15:0] pc; logic [7:0] a, x, y, p, sp; logic [31:0] cyc; } nestest_state_t;
    nestest_state_t nestest_expected [$];
    int          nestest_index;
    int          nestest_cycle_base;
    int          nestest_first_cycle_mismatch;
    string       nestest_cycle_note;

    function automatic bit blargg_signature_ok();
        return (blargg_sig[0] == 8'hDE) && (blargg_sig[1] == 8'hB0) && (blargg_sig[2] == 8'h61);
    endfunction

    function automatic string blargg_text_string();
        string text;
        text = "";
        for (int i = 0; (i < blargg_text_len) && (i < 1024); i++) begin
            if (blargg_text[i] == 8'h00)
                break;
            text = {text, string'(blargg_text[i])};
        end
        return text;
    endfunction

    // Nametable 0 as text: tiles $20-$7E are blargg's ASCII font.
    function automatic string screen_text();
        string text;
        string line;
        bit    blank;
        text = "";
        for (int row = 0; row < 30; row++) begin
            line  = "";
            blank = 1'b1;
            for (int col = 0; col < 32; col++) begin
                automatic logic [7:0] tile = dut.u_nes_vga_bg_test.r_nametable[row * 32 + col];
                if ((tile >= 8'h20) && (tile < 8'h7F)) begin
                    line = {line, string'(tile)};
                    if (tile != 8'h20)
                        blank = 1'b0;
                end else begin
                    line = {line, " "};
                end
            end
            if (!blank)
                text = {text, line, "\n"};
        end
        return text;
    endfunction

    function automatic string upper(input string text);
        string result;
        result = text;
        for (int i = 0; i < result.len(); i++)
            if ((result[i] >= "a") && (result[i] <= "z"))
                result[i] = result[i] - 8'd32;
        return result;
    endfunction

    function automatic bit contains(input string haystack, input string needle);
        if (needle.len() == 0)
            return 1'b1;
        for (int i = 0; i + needle.len() <= haystack.len(); i++)
            if (haystack.substr(i, i + needle.len() - 1) == needle)
                return 1'b1;
        return 1'b0;
    endfunction

    task automatic public_report(input string reason);
        string screen;
        string text;
        logic [7:0] zp_f8;
        bit    passed;
        screen = screen_text();
        text   = blargg_text_string();
        zp_f8  = dut.u_nes_cpu_map.u_cpu_ram.mem[11'h0F8];
        $display("GATE_X: protocol=%s reason=%s cpu_cycles=%0d resets=%0d", public_protocol, reason,
                 event_cpu_cycle, public_resets);
        $display("GATE_X: $6000 signature=%02h%02h%02h status=%02h%s", blargg_sig[0], blargg_sig[1],
                 blargg_sig[2], blargg_status, blargg_status_seen ? "" : " (never written)");
        $display("GATE_X: $6004 text:\n%s", text);
        $display("GATE_X: zero page $F8=%02h $02=%02h $03=%02h", zp_f8,
                 dut.u_nes_cpu_map.u_cpu_ram.mem[11'h002], dut.u_nes_cpu_map.u_cpu_ram.mem[11'h003]);
        $display("GATE_X: screen:\n%s", screen);
        case (public_protocol)
            "6000":    passed = blargg_signature_ok() && blargg_status_seen && (blargg_status == 8'h00);
            "f8":      passed = (reason == "final loop") && (zp_f8 == 8'h01);
            "screen":  passed = (reason == "final loop") && contains(upper(screen), "PASSED") &&
                                !contains(upper(screen), "FAIL");
            "screen_end": passed = (reason == "timeout") && contains(upper(screen), "PASSED") &&
                                   !contains(upper(screen), "FAIL");
            "code01":  passed = (reason == "final loop") && contains(screen, "$01");
            // nestest writes a nonzero error code to $02/$03 only on a failure, so
            // 0 or unwritten (X in a 4-state simulator) counts as no error.
            "nestest": passed = (reason == "nestest log end") && (nestest_first_cycle_mismatch < 0) &&
                                ((dut.u_nes_cpu_map.u_cpu_ram.mem[11'h002] === 8'h00) ||
                                 $isunknown(dut.u_nes_cpu_map.u_cpu_ram.mem[11'h002])) &&
                                ((dut.u_nes_cpu_map.u_cpu_ram.mem[11'h003] === 8'h00) ||
                                 $isunknown(dut.u_nes_cpu_map.u_cpu_ram.mem[11'h003]));
            default:   passed = 1'b0;
        endcase
        if (public_protocol == "nestest")
            $display("GATE_X: nestest matched %0d/%0d states; %s", nestest_index, nestest_expected.size(),
                     nestest_cycle_note);
        public_done = 1'b1;
        if (passed) begin
            if (cpu_cycles_checked == 0)
                $fatal(1, "FAIL: no CPU cycle was checked for three PPU dots");
            $display("INFO: %0d CPU cycles, each three PPU dots", cpu_cycles_checked);
            $display("PASS: public ROM (%s, %s)", public_protocol, reason);
            $finish;
        end else begin
            $fatal(1, "FAIL: public ROM (%s, %s)", public_protocol, reason);
        end
    endtask

    always @(posedge dut.w_cpu_clk) begin : GATE_X_MONITOR
        if (public_enabled && rst_n && !public_done) begin
            if (!dut.w_cpu_rd_wr_n) begin
                if (dut.w_cpu_adr >= 16'h6001 && dut.w_cpu_adr <= 16'h6003)
                    blargg_sig[dut.w_cpu_adr - 16'h6001] = dut.w_cpu_dat_o;
                if (dut.w_cpu_adr >= 16'h6004 && dut.w_cpu_adr < 16'h6404) begin
                    blargg_text[dut.w_cpu_adr - 16'h6004] = dut.w_cpu_dat_o;
                    if (int'(dut.w_cpu_adr - 16'h6004) >= blargg_text_len)
                        blargg_text_len = int'(dut.w_cpu_adr - 16'h6004) + 1;
                end
                if ((dut.w_cpu_adr == 16'h6000) && blargg_signature_ok()) begin
                    blargg_status      = dut.w_cpu_dat_o;
                    blargg_status_seen = 1'b1;
                    if (dut.w_cpu_dat_o == 8'h81)
                        public_reset_pending = 1'b1;
                    else if ((dut.w_cpu_dat_o < 8'h80) && (public_protocol == "6000"))
                        public_report("$6000 status");
                end
            end
            if (dut.w_cpu_sync) begin
                if ((dut.w_cpu_dat_i == 8'h4C) && (public_prev_op == 8'h4C) &&
                    (dut.w_cpu_adr == public_prev_pc) &&
                    dut.u_cpu.u_register_file.o_p[2] && !dut.w_ppu_ctrl[7])
                    public_self_loops = public_self_loops + 1;
                else
                    public_self_loops = 0;
                public_prev_pc = dut.w_cpu_adr;
                public_prev_op = dut.w_cpu_dat_i;
                if ((public_self_loops >= 3) && (public_protocol != "6000") &&
                    (public_protocol != "nestest"))
                    public_report("final loop");
                if (public_protocol == "nestest")
                    nestest_check();
            end
        end
    end : GATE_X_MONITOR

    // nestest: compare the state at each instruction fetch with the log line
    // for that instruction. The log's registers are the values before the
    // instruction runs, which is what the register file holds at its fetch.
    task automatic nestest_check();
        nestest_state_t want;
        if (nestest_index >= nestest_expected.size()) begin
            public_report("nestest log end");
            return;
        end
        want = nestest_expected[nestest_index];
        if (nestest_index == 0)
            nestest_cycle_base = int'(event_cpu_cycle) - int'(want.cyc);
        if ((dut.w_cpu_adr !== want.pc) ||
            (dut.u_cpu.u_register_file.o_a  !== want.a) ||
            (dut.u_cpu.u_register_file.o_x  !== want.x) ||
            (dut.u_cpu.u_register_file.o_y  !== want.y) ||
            ((dut.u_cpu.u_register_file.o_p & 8'hCF) !== (want.p & 8'hCF)) ||
            (dut.u_cpu.u_register_file.o_sp !== want.sp)) begin
            $display("GATE_X: nestest line %0d differs: expected PC:%04h A:%02h X:%02h Y:%02h P:%02h SP:%02h, got PC:%04h A:%02h X:%02h Y:%02h P:%02h SP:%02h",
                     nestest_index + 1, want.pc, want.a, want.x, want.y, want.p, want.sp,
                     dut.w_cpu_adr, dut.u_cpu.u_register_file.o_a, dut.u_cpu.u_register_file.o_x,
                     dut.u_cpu.u_register_file.o_y, dut.u_cpu.u_register_file.o_p,
                     dut.u_cpu.u_register_file.o_sp);
            public_report("nestest register mismatch");
            return;
        end
        if ((nestest_first_cycle_mismatch < 0) &&
            (int'(event_cpu_cycle) - nestest_cycle_base != int'(want.cyc))) begin
            nestest_first_cycle_mismatch = nestest_index;
            $sformat(nestest_cycle_note,
                     "cycle counts first differ at line %0d (PC %04h): log CYC:%0d, this core %0d",
                     nestest_index + 1, want.pc, want.cyc, int'(event_cpu_cycle) - nestest_cycle_base);
        end
        nestest_index = nestest_index + 1;
    endtask

    // A ROM that writes $81 to $6000 asks for the reset button. Press it
    // after about 100 ms (blargg's minimum) and keep RAM, as a console does.
    always @(posedge clk) begin : GATE_X_RESET
        if (public_enabled && public_reset_pending && !public_done) begin
            public_reset_pending = 1'b0;
            blargg_status_seen   = 1'b0;
            repeat (5000000) @(posedge clk);
            rst_n = 1'b0;
            repeat (200) @(posedge clk);
            rst_n = 1'b1;
            public_resets = public_resets + 1;
        end
    end : GATE_X_RESET

    // =========================================================================
    // Main stimulus + pass/fail
    // =========================================================================
    initial begin
        fetch_count           = 0;
        first_fetch_addr_i    = -1;
        hit_entry_count       = 0;
        unique_fetch_count    = 0;
        expected_reset_vector = 16'h8000;
        expected_irq_vector   = 16'h8000;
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
        golden_state_trace_path = "";
        golden_state_trace_entries = 0;
        golden_state_trace_count = 0;
        record_golden_state_path = "";
        record_golden_state_enabled = 1'b0;
        record_golden_state_fd = 0;
        expected_frame_crc32   = 32'h00000000;
        have_expected_frame_crc32 = 1'b0;
        expected_nmi_edges     = 16'h0000;
        have_expected_nmi_edges = 1'b0;
        expected_irq_edges     = 16'h0000;
        have_expected_irq_edges = 1'b0;
        sim_cycles            = DEFAULT_CYCLES;
        require_mapper4_integration = 1'b0;
        mapper4_milestones    = 5'b00000;
        mapper4_active_seen   = 1'b0;
        mapper4_chr_mode0_seen = 1'b0;
        mapper4_chr_mode1_seen = 1'b0;
        mapper4_irq_seen      = 1'b0;
        mapper4_irq_fetch_seen = 1'b0;
        mapper4_irq_ack_seen  = 1'b0;
        mapper4_irq_ack_pending = 1'b0;
        mapper4_prg_reads_seen = 8'h00;
        mapper4_prg_mode1_started = 1'b0;
        bmp_path              = "sw/out/nes_frame.ppm";
        capture_frame         = 1;

        rst_n        = 1'b0;
        btn1_a_n     = 1'b1; btn1_b_n     = 1'b1;
        btn1_sel_n   = 1'b1; btn1_start_n = 1'b1;
        btn1_up_n    = 1'b1; btn1_down_n  = 1'b1;
        btn1_left_n  = 1'b1; btn1_right_n = 1'b1;
        btn2_a_n     = 1'b1; btn2_b_n     = 1'b1;
        btn2_sel_n   = 1'b1; btn2_start_n = 1'b1;
        btn2_up_n    = 1'b1; btn2_down_n  = 1'b1;
        btn2_left_n  = 1'b1; btn2_right_n = 1'b1;

        for (fetch_idx = 0; fetch_idx < 64; fetch_idx = fetch_idx + 1)
            unique_fetch_addrs[fetch_idx] = 16'h0000;

        void'($value$plusargs("expected_reset_vector=%h", expected_reset_vector));
        void'($value$plusargs("expected_irq_vector=%h", expected_irq_vector));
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
        void'($value$plusargs("require_mapper4_integration=%d", require_mapper4_integration));
        void'($value$plusargs("golden_state_trace_entries=%d", golden_state_trace_entries));
        have_expected_frame_crc32 = $value$plusargs("expected_frame_crc32=%h", expected_frame_crc32);
        have_expected_nmi_edges   = $value$plusargs("expected_nmi_edges=%d", expected_nmi_edges);
        have_expected_irq_edges   = $value$plusargs("expected_irq_edges=%d", expected_irq_edges);

        if ($value$plusargs("reference_trace=%s", reference_trace_path)) begin
            if ((reference_trace_entries <= 0) || (reference_trace_entries > 256))
                $fatal(1, "FAIL: reference_trace_entries must be between 1 and 256");
            $readmemh(reference_trace_path, reference_trace);
        end else if (reference_trace_entries != 0) begin
            $fatal(1, "FAIL: reference_trace_entries requires reference_trace");
        end

        // Gate W: either compare against a golden state trace, or record a fresh one.
        if ($value$plusargs("golden_state_trace=%s", golden_state_trace_path)) begin
            if ((golden_state_trace_entries <= 0) || (golden_state_trace_entries > 256))
                $fatal(1, "FAIL: golden_state_trace_entries must be between 1 and 256");
            $readmemh(golden_state_trace_path, golden_state_trace);
        end else if (golden_state_trace_entries != 0) begin
            $fatal(1, "FAIL: golden_state_trace_entries requires golden_state_trace");
        end

        if ($value$plusargs("record_golden_state_trace=%s", record_golden_state_path)) begin
            if (golden_state_trace_entries != 0)
                $fatal(1, "FAIL: record_golden_state_trace cannot be combined with golden_state_trace");
            record_golden_state_enabled = 1'b1;
            record_golden_state_fd = $fopen(record_golden_state_path, "w");
            if (record_golden_state_fd == 0)
                $fatal(1, "FAIL: cannot open record_golden_state_trace file: %s", record_golden_state_path);
        end

        // Gate W: system event trace, compared (+event_trace) or recorded (+record_event_trace).
        event_trace_compare = 1'b0;
        event_trace_record  = 1'b0;
        event_trace_fd      = 0;
        event_trace_count   = 0;
        event_trace_min_adr = 16'h2000;
        debug_bus_from      = -1;
        debug_bus_to        = -2;
        void'($value$plusargs("debug_bus_from=%d", debug_bus_from));
        void'($value$plusargs("debug_bus_to=%d", debug_bus_to));
        void'($value$plusargs("event_trace_min_adr=%h", event_trace_min_adr));
        if ($value$plusargs("event_trace=%s", event_trace_path)) begin
            event_word_t golden_word;
            event_trace_fd = $fopen(event_trace_path, "r");
            if (event_trace_fd == 0)
                $fatal(1, "FAIL: cannot open event_trace file: %s", event_trace_path);
            while ($fscanf(event_trace_fd, "%h\n", golden_word) == 1)
                event_golden.push_back(golden_word);
            $fclose(event_trace_fd);
            event_trace_fd = 0;
            if (event_golden.size() == 0)
                $fatal(1, "FAIL: event_trace file holds no events: %s", event_trace_path);
            event_trace_compare = 1'b1;
        end
        if ($value$plusargs("record_event_trace=%s", record_event_trace_path)) begin
            if (event_trace_compare)
                $fatal(1, "FAIL: record_event_trace cannot be combined with event_trace");
            event_trace_fd = $fopen(record_event_trace_path, "w");
            if (event_trace_fd == 0)
                $fatal(1, "FAIL: cannot open record_event_trace file: %s", record_event_trace_path);
            event_trace_record = 1'b1;
        end

        // Gate X: public test ROM mode.
        public_enabled       = $value$plusargs("public_rom=%s", public_protocol);
        public_done          = 1'b0;
        public_resets        = 0;
        public_reset_pending = 1'b0;
        blargg_status        = 8'h00;
        blargg_status_seen   = 1'b0;
        blargg_text_len      = 0;
        public_prev_pc       = 16'h0000;
        public_prev_op       = 8'h00;
        public_self_loops    = 0;
        nestest_index        = 0;
        nestest_cycle_base   = 0;
        nestest_first_cycle_mismatch = -1;
        nestest_cycle_note   = "cycle counts match the log";
        for (int i = 0; i < 3; i++) blargg_sig[i] = 8'h00;
        for (int i = 0; i < 1024; i++) blargg_text[i] = 8'h00;
        if (public_enabled && (public_protocol == "nestest")) begin
            string          nestest_path;
            integer         nestest_fd;
            nestest_state_t nestest_word;
            if (!$value$plusargs("nestest_log=%s", nestest_path))
                $fatal(1, "FAIL: +public_rom=nestest needs +nestest_log");
            nestest_fd = $fopen(nestest_path, "r");
            if (nestest_fd == 0)
                $fatal(1, "FAIL: cannot open nestest_log file: %s", nestest_path);
            while ($fscanf(nestest_fd, "%h\n", nestest_word) == 1)
                nestest_expected.push_back(nestest_word);
            $fclose(nestest_fd);
            if (nestest_expected.size() == 0)
                $fatal(1, "FAIL: nestest_log holds no states: %s", nestest_path);
        end

        repeat (20) @(posedge clk);
        rst_n = 1'b1;

        // Not repeat (sim_cycles): Verilator truncates a repeat count to 32 bits, so a
        // budget above 2^31 cycles (instr_test-v5/official_only: 3000 frames) went
        // negative and the run ended at once.
        for (longint cycle = 0; cycle < sim_cycles; cycle++)
            @(posedge clk);

        if (public_enabled)
            public_report("timeout");

        write_ppm(bmp_path);

        if (record_golden_state_enabled && (record_golden_state_fd != 0))
            $fclose(record_golden_state_fd);
        if (event_trace_record)
            $fclose(event_trace_fd);
        if (event_trace_record || event_trace_compare)
            $display("GATE_W: event_trace=%0d/%0d (%s) cpu_cycles=%0d",
                     event_trace_count, event_trace_compare ? event_golden.size() : event_trace_count,
                     event_trace_compare ? "compare" : "record", event_cpu_cycle);
        if (event_trace_compare && (event_trace_count != event_golden.size()))
            $fatal(1, "FAIL: event trace ended early: %0d of %0d events; the next golden event is at CPU cycle %0d: %040h",
                   event_trace_count, event_golden.size(),
                   event_golden[event_trace_count][159:128], event_golden[event_trace_count]);

`ifdef NES_FRAME_BUFFER
        finish_frame_buffer();
`endif
        computed_frame_crc32 = frame_crc32();
        $display("GATE_W: frame_crc32=%08h nmi_edges=%0d irq_edges=%0d golden_state_trace=%0d/%0d",
                 computed_frame_crc32, nmi_edge_count, irq_edge_count,
                 golden_state_trace_count, golden_state_trace_entries);

        $display("NES ROM sim: fetch=%0d unique=%0d first=%04h hit=%0d vec=%04h vsync=%0d write_hits=%0d bus_writes=%0d trace=%0d/%0d",
                 fetch_count, unique_fetch_count, first_fetch_addr_i[15:0], hit_entry_count,
                 expected_reset_vector, vsync_count, expected_write_hits,
                 bus_write_count, reference_trace_count, reference_trace_entries);

        if (fetch_count == 0 || first_fetch_addr_i < 0)
            $fatal(1, "FAIL: no CPU instruction fetches observed");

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

        if (golden_state_trace_entries != 0 && golden_state_trace_count != golden_state_trace_entries)
            $fatal(1, "FAIL: golden state trace incomplete (%0d/%0d)",
                   golden_state_trace_count, golden_state_trace_entries);

        if (have_expected_frame_crc32 && (computed_frame_crc32 !== expected_frame_crc32))
            $fatal(1, "FAIL: frame CRC32 mismatch: expected %08h, got %08h",
                   expected_frame_crc32, computed_frame_crc32);

        if (have_expected_nmi_edges && (nmi_edge_count !== expected_nmi_edges))
            $fatal(1, "FAIL: NMI edge count mismatch: expected %0d, got %0d",
                   expected_nmi_edges, nmi_edge_count);

        if (have_expected_irq_edges && (irq_edge_count !== expected_irq_edges))
            $fatal(1, "FAIL: IRQ edge count mismatch: expected %0d, got %0d",
                   expected_irq_edges, irq_edge_count);

        if (bus_write_count < min_bus_writes)
            $fatal(1, "FAIL: CPU write count too small (%0d < %0d)",
                   bus_write_count, min_bus_writes);

        if (reference_trace_count != reference_trace_entries)
            $fatal(1, "FAIL: reference trace incomplete (%0d/%0d)",
                   reference_trace_count, reference_trace_entries);

        if (require_mapper4_integration) begin
            $display("MMC3 Gate R: milestones=%05b prg=%02h active=%0b chr_modes=%0b/%0b banks=%02h,%02h,%02h,%02h,%02h,%02h mode=%0b mirror=%0h irq=%0b fetch=%0b ack=%0b",
                     mapper4_milestones, mapper4_prg_reads_seen,
                     mapper4_active_seen,
                     mapper4_chr_mode0_seen, mapper4_chr_mode1_seen,
                     dut.w_cart_mapper4_chr_bank0_2k, dut.w_cart_mapper4_chr_bank1_2k,
                     dut.w_cart_mapper4_chr_bank2_1k, dut.w_cart_mapper4_chr_bank3_1k,
                     dut.w_cart_mapper4_chr_bank4_1k, dut.w_cart_mapper4_chr_bank5_1k,
                     dut.w_cart_mapper4_chr_2k_mode, dut.w_cart_mirror_mode,
                     mapper4_irq_seen, mapper4_irq_fetch_seen, mapper4_irq_ack_seen);
            if (!mapper4_active_seen)
                $fatal(1, "FAIL: mapper 4 was not active through the integrated cartridge path");
            if (mapper4_prg_reads_seen !== 8'hFF)
                $fatal(1, "FAIL: MMC3 PRG window observations incomplete (%02h)",
                       mapper4_prg_reads_seen);
            if (!mapper4_chr_mode0_seen || !mapper4_chr_mode1_seen)
                $fatal(1, "FAIL: six-register MMC3 CHR routing was not observed in both modes");
            if (mapper4_milestones !== 5'b11111)
                $fatal(1, "FAIL: MMC3 Gate R milestones incomplete (%05b)", mapper4_milestones);
            if (!mapper4_irq_seen || !mapper4_irq_fetch_seen)
                $fatal(1, "FAIL: MMC3 IRQ did not reach the CPU vector path");
            if (!mapper4_irq_ack_seen || !dut.w_cpu_irq_n)
                $fatal(1, "FAIL: MMC3 IRQ was not acknowledged through $E000");
        end

        if (vsync_count == 0)
            $fatal(1, "FAIL: no vsync pulses — VGA output not toggling");

        if (require_mapper4_integration)
            $display("PASS: Gate R integrated MMC3 PRG/CHR banking and CPU IRQ checks");
        else begin
            if (cpu_cycles_checked == 0)
                $fatal(1, "FAIL: no CPU cycle was checked for three PPU dots");
            $display("INFO: %0d CPU cycles, each three PPU dots", cpu_cycles_checked);
            $display("PASS: entry point reached, enabled checks passed, VGA active, PPM written");
        end
        $finish;
    end

endmodule

`default_nettype wire
