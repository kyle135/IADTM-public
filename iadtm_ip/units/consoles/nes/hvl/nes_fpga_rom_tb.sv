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
//   +expected_nmi_edges=N             expected count of NMI assertions during the run (Gate W)
//   +expected_irq_edges=N             expected count of IRQ assertions during the run (Gate W)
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
    int        sim_cycles;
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

    always @(posedge dut.w_cpu_clk) begin
        if (mapper4_irq_ack_pending) begin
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
                24'h000FEE: $fatal(1, "FAIL: MMC3 Gate R ROM reported a bank-window mismatch");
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

        repeat (20) @(posedge clk);
        rst_n = 1'b1;

        repeat (sim_cycles) @(posedge clk);

        write_ppm(bmp_path);

        if (record_golden_state_enabled && (record_golden_state_fd != 0))
            $fclose(record_golden_state_fd);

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
        else
            $display("PASS: entry point reached, enabled checks passed, VGA active, PPM written");
        $finish;
    end

endmodule

`default_nettype wire
