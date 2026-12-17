// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Integration testbench for sms_fpga_top. Boots the real Z80 against the sms_cpu_map
//  JP-$0000 ROM stub and checks:
//    - Z80 opcode/operand fetch at 0x0000 and 0x0001 (proof the CPU is running)
//    - VGA hsync/vsync actually toggle
//    - optional, plusarg-gated: VDP sprite overflow/collision status, status-clear-
//      on-read, masked status values, and PPM frame capture with a motion check
//  Default run needs no plusargs; the extra checks are opt-in (see the table below).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sms_fpga_top_tb;

    string vcd_path;
    int    vcd_depth;
    bit    vcd_enable;

    logic        clk;
    logic        rst_n;
    wire [1:0]   leds;
    logic [1:0]  ckey;
    wire [3:0]   dig;
    wire [7:0]   seg;
    wire         beep;
    wire         vga_hsync;
    wire         vga_vsync;
    wire [7:0]   vga_r;
    wire [7:0]   vga_g;
    wire [7:0]   vga_b;
    wire [4:0]   vga_r_pins;
    wire [5:0]   vga_g_pins;
    wire [4:0]   vga_b_pins;
    wire         sd_mosi;
    wire         sd_cs_n;
    logic        sd_miso;
    wire         sd_clk;

    assign vga_r = dut.w_pixel_r;
    assign vga_g = dut.w_pixel_g;
    assign vga_b = dut.w_pixel_b;

    always #10 clk = ~clk;   // 20 ns period = 50 MHz board clock

    // Shared flag: FRAME_CAPTURE sets this when all frames are written
    bit g_frames_done = 1'b0;

    //-----------------------------------------------------------------------------------
    // VGA frame capture + motion-check monitor
    //   Activated by +cap_frames=N  (0 = disabled, default)
    //   Output directory:  +frame_dir=path  (default sw/out)
    //   PPM files: {frame_dir}/sms_frame_0.ppm ... sms_frame_N-1.ppm
    //-----------------------------------------------------------------------------------
    initial begin : FRAME_CAPTURE
        integer      fd;
        integer      max_frames;
        integer      frame_cnt;
        integer      px_written;
        integer      nonblack_px;
        integer      check_after_frame;
        integer      min_motion_px;
        bit          check_enable;
        integer      first_nonblack_frame;
        integer      last_nonblack_frame;
        real         sum_x;
        real         sum_y;
        real         first_cx;
        real         first_cy;
        real         last_cx;
        real         last_cy;
        real         dx;
        real         dy;
        real         dist2;
        string       frame_dir;
        string       fname;
        logic        prev_vsync;

        max_frames = 0;
        void'($value$plusargs("cap_frames=%0d", max_frames));
        frame_dir  = "sw/out";
        void'($value$plusargs("frame_dir=%s", frame_dir));
        check_enable = $test$plusargs("check_frames");
        check_after_frame = 6;
        min_motion_px = 2;
        void'($value$plusargs("check_after_frame=%0d", check_after_frame));
        void'($value$plusargs("min_motion_px=%0d", min_motion_px));

        if (max_frames > 0) begin
            fd         = 0;
            frame_cnt  = 0;
            px_written = 0;
            nonblack_px = 0;
            sum_x = 0.0;
            sum_y = 0.0;
            first_nonblack_frame = -1;
            last_nonblack_frame = -1;
            first_cx = 0.0;
            first_cy = 0.0;
            last_cx = 0.0;
            last_cy = 0.0;
            prev_vsync = 1'b1;

            @(posedge rst_n);

            forever begin
                @(posedge clk);

                // Rising edge of vsync (active-low, so rise = end of sync pulse)
                // → start accumulating a new frame
                if (vga_vsync === 1'b1 && prev_vsync === 1'b0 && frame_cnt < max_frames) begin
                    fname = $sformatf("%s/sms_frame_%0d.ppm", frame_dir, frame_cnt);
                    fd = $fopen(fname, "w");
                    if (fd == 0) $fatal(1, "FRAME_CAPTURE: cannot open %0s", fname);
                    $fwrite(fd, "P3\n640 480\n255\n");
                    px_written = 0;
                    nonblack_px = 0;
                    sum_x = 0.0;
                    sum_y = 0.0;
                end

                // Active pixel: write R G B to PPM
                if (dut.w_active_video === 1'b1 && fd != 0) begin
                    $fwrite(fd, "%0d %0d %0d ", vga_r, vga_g, vga_b);
                    px_written = px_written + 1;
                    if ((vga_r != 8'h00) || (vga_g != 8'h00) || (vga_b != 8'h00)) begin
                        nonblack_px = nonblack_px + 1;
                        sum_x = sum_x + real'(dut.w_h_count);
                        sum_y = sum_y + real'(dut.w_v_count);
                    end
                    if (px_written % 640 == 0) $fwrite(fd, "\n");
                end

                // Falling edge of vsync → frame data done, close file
                if (vga_vsync === 1'b0 && prev_vsync === 1'b1 && fd != 0) begin
                    $fclose(fd);
                    fd = 0;
                    if (nonblack_px > 0) begin
                        last_nonblack_frame = frame_cnt;
                        last_cx = sum_x / real'(nonblack_px);
                        last_cy = sum_y / real'(nonblack_px);
                        if (first_nonblack_frame < 0) begin
                            first_nonblack_frame = frame_cnt;
                            first_cx = last_cx;
                            first_cy = last_cy;
                        end
                    end
                    $display("INFO: wrote %s (%0d px, nonblack=%0d)", fname, px_written, nonblack_px);
                    frame_cnt = frame_cnt + 1;
                    if (frame_cnt >= max_frames) break;
                end

                prev_vsync = vga_vsync;
            end

            $display("INFO: FRAME_CAPTURE done (%0d frames)", frame_cnt);
            if (check_enable) begin
                if ((first_nonblack_frame < 0) || (first_nonblack_frame < check_after_frame)) begin
                    $fatal(1, "FAIL: No visible non-black content found at/after frame %0d", check_after_frame);
                end

                if (last_nonblack_frame <= first_nonblack_frame) begin
                    $fatal(1, "FAIL: Non-black content found but no later frame available for motion check");
                end

                dx = last_cx - first_cx;
                dy = last_cy - first_cy;
                dist2 = (dx * dx) + (dy * dy);
                if (dist2 < real'(min_motion_px * min_motion_px)) begin
                    $fatal(1,
                           "FAIL: Visible content does not move enough (dist2=%0f, threshold=%0d^2)",
                           dist2,
                           min_motion_px);
                end

                $display("PASS: Frame checker first_nonblack=%0d last_nonblack=%0d motion_dist2=%0f",
                         first_nonblack_frame,
                         last_nonblack_frame,
                         dist2);
            end
            g_frames_done = 1'b1;
            $finish;
        end
    end : FRAME_CAPTURE

    initial begin : VCD_SETUP
        vcd_enable = $test$plusargs("vcd");
        if ($value$plusargs("vcdfile=%s", vcd_path))
            vcd_enable = 1'b1;

        if (vcd_enable) begin
            if (vcd_path == "")
                vcd_path = "sms_fpga_top_tb.vcd";
            if (!$value$plusargs("vcddepth=%d", vcd_depth))
                vcd_depth = 0;
            $display("INFO: VCD enabled file=%0s depth=%0d", vcd_path, vcd_depth);
            $dumpfile(vcd_path);
            $dumpvars(vcd_depth, sms_fpga_top_tb);
        end
    end

    initial begin : STIMULUS
        int cyc;
        int sim_cycles;
        bit seen_fetch_0000;
        bit seen_fetch_0001;
        bit expect_render_ovr;
        bit expect_status_ovr;
        bit expect_status_col;
        bit expect_status_col_clear;
        bit expect_status_ovr_clear;
        bit expect_status_read;
        bit expect_status_read_value;
        bit expect_status_bus_value;
        bit seen_render_ovr;
        bit seen_status_ovr;
        bit seen_status_col;
        bit seen_status_col_read;
        bit seen_status_col_cleared;
        bit seen_status_ovr_cleared;
        bit seen_any_status_read;
        bit seen_status_read_value_match;
        bit seen_status_bus_value_match;
        int expect_status_read_mask;
        int expect_status_read_value_bits;
        int expect_status_bus_mask;
        int expect_status_bus_value_bits;
        int last_status_read_value;
        bit prev_hsync;
        bit prev_vsync;
        int hsync_edges;
        int vsync_edges;
        bit expect_pixel;
        int expect_pixel_h;
        int expect_pixel_v;
        int expect_pixel_r;
        int expect_pixel_g;
        int expect_pixel_b;
        bit seen_pixel_sample;
        int last_pixel_r;
        int last_pixel_g;
        int last_pixel_b;
        bit expect_line_int_check;
        int expect_line_int_frames;
        int expect_line_int_total;
        bit line_int_active;
        int line_int_frames_seen;
        int line_int_pulse_count;
        bit prev_vsync_li;
        bit expect_no_cpu_line_int;
        bit seen_cpu_line_int;

        clk      = 1'b0;
        rst_n     = 1'b0;
        ckey     = 2'b11;
        sd_miso  = 1'b1;
        seen_fetch_0000 = 1'b0;
        seen_fetch_0001 = 1'b0;
        expect_render_ovr = 1'b0;
        expect_status_ovr = 1'b0;
        expect_status_col = 1'b0;
        expect_status_col_clear = 1'b0;
        expect_status_ovr_clear = 1'b0;
        expect_status_read = 1'b0;
        expect_status_read_value = 1'b0;
        expect_status_bus_value = 1'b0;
        seen_render_ovr = 1'b0;
        seen_status_ovr = 1'b0;
        seen_status_col = 1'b0;
        seen_status_col_read = 1'b0;
        seen_status_col_cleared = 1'b0;
        seen_status_ovr_cleared = 1'b0;
        seen_any_status_read = 1'b0;
        seen_status_read_value_match = 1'b0;
        seen_status_bus_value_match = 1'b0;
        expect_status_read_mask = 0;
        expect_status_read_value_bits = 0;
        expect_status_bus_mask = 0;
        expect_status_bus_value_bits = 0;
        last_status_read_value = 0;
        prev_hsync = 1'b0;
        prev_vsync = 1'b0;
        hsync_edges = 0;
        vsync_edges = 0;
        expect_pixel = 1'b0;
        expect_pixel_h = 0;
        expect_pixel_v = 0;
        expect_pixel_r = 0;
        expect_pixel_g = 0;
        expect_pixel_b = 0;
        seen_pixel_sample = 1'b0;
        last_pixel_r = -1;
        last_pixel_g = -1;
        last_pixel_b = -1;
        expect_line_int_check = 1'b0;
        expect_line_int_frames = 0;
        expect_line_int_total = 0;
        line_int_active = 1'b0;
        line_int_frames_seen = 0;
        line_int_pulse_count = 0;
        prev_vsync_li = 1'b0;
        expect_no_cpu_line_int = 1'b0;
        seen_cpu_line_int = 1'b0;

        // Opt-in check plusargs (a default run needs none):
        //   +sim_cycles=N              board clocks to run (default 600000)
        //   +cap_frames=N +frame_dir=  capture N PPM frames (see FRAME_CAPTURE above)
        //   +expect_render_ovr         require a renderer w_sprite_ovr pulse
        //   +expect_status_ovr         require VDP r_status_ovr set
        //   +expect_status_col         require VDP r_status_col set
        //   +expect_status_col_clear   require a ctrl read AND r_status_col clearing after it
        //   +expect_status_ovr_clear   require a ctrl read AND r_status_ovr clearing after it
        //   +expect_status_read        require any ctrl-port status read
        //   +expect_status_read_mask=M +expect_status_read_value=V : (last status & M)==V
        //   +expect_status_bus_mask=M  +expect_status_bus_value=V  : (live ctrl rdata & M)==V
        //   +expect_pixel +expect_pixel_h=H +expect_pixel_v=V
        //   +expect_pixel_r=R +expect_pixel_g=G +expect_pixel_b=B : require the pixel at VGA
        //       (h_count,v_count)=(H,V) to equal (R,G,B) at least once during the run
        //   +expect_line_int_frames=N +expect_line_int_total=T : count renderer-internal
        //       line-interrupt pulses (dut.u_sms_vdp_render.r_line_int) across N frames
        //       starting at the first vsync falling edge; require the total to equal T
        //   +expect_no_cpu_line_int    require the CPU-visible w_line_int_n never asserts
        //       (e.g. to prove IE1=0 suppresses it even though the counter keeps running)
        sim_cycles = 600000;  // default watchdog length, in 50 MHz board clocks
        void'($value$plusargs("sim_cycles=%d", sim_cycles));
        expect_render_ovr = $test$plusargs("expect_render_ovr");
        expect_status_ovr = $test$plusargs("expect_status_ovr");
        expect_status_col = $test$plusargs("expect_status_col");
        expect_status_col_clear = $test$plusargs("expect_status_col_clear");
        expect_status_ovr_clear = $test$plusargs("expect_status_ovr_clear");
        expect_status_read = $test$plusargs("expect_status_read");
        // Masked status-read/bus checks enable only when BOTH the mask and value plusargs
        // are given (seed from the mask, then clear unless the value plusarg is present).
        expect_status_read_value = $value$plusargs("expect_status_read_mask=%d", expect_status_read_mask);
        if (!$value$plusargs("expect_status_read_value=%d", expect_status_read_value_bits))
            expect_status_read_value = 1'b0;
        expect_status_bus_value = $value$plusargs("expect_status_bus_mask=%d", expect_status_bus_mask);
        if (!$value$plusargs("expect_status_bus_value=%d", expect_status_bus_value_bits))
            expect_status_bus_value = 1'b0;
        expect_pixel = $test$plusargs("expect_pixel");
        void'($value$plusargs("expect_pixel_h=%d", expect_pixel_h));
        void'($value$plusargs("expect_pixel_v=%d", expect_pixel_v));
        void'($value$plusargs("expect_pixel_r=%d", expect_pixel_r));
        void'($value$plusargs("expect_pixel_g=%d", expect_pixel_g));
        void'($value$plusargs("expect_pixel_b=%d", expect_pixel_b));
        expect_line_int_check = $value$plusargs("expect_line_int_frames=%d", expect_line_int_frames);
        if (!$value$plusargs("expect_line_int_total=%d", expect_line_int_total))
            expect_line_int_check = 1'b0;
        expect_no_cpu_line_int = $test$plusargs("expect_no_cpu_line_int");

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        prev_hsync = vga_hsync;
        prev_vsync = vga_vsync;
        prev_vsync_li = vga_vsync;

        for (cyc = 0; cyc < sim_cycles; cyc = cyc + 1) begin
            @(posedge clk);

            if (g_frames_done) break;  // frame capture completed

            if (vga_hsync != prev_hsync) begin
                hsync_edges = hsync_edges + 1;
                prev_hsync = vga_hsync;
            end
            if (vga_vsync != prev_vsync) begin
                vsync_edges = vsync_edges + 1;
                prev_vsync = vga_vsync;
            end

            // Watch the Z80 fetch the bring-up stub bytes at 0x0000/0x0001 (JP $0000):
            // proof the core is fetching from cart ROM.
            if ((dut.w_cpu_mreq_n == 1'b0) && (dut.w_cpu_rd_n == 1'b0)) begin
                if (dut.w_cpu_adr == 16'h0000)
                    seen_fetch_0000 = 1'b1;

                if (dut.w_cpu_adr == 16'h0001)
                    seen_fetch_0001 = 1'b1;
            end

            if (dut.w_sprite_ovr == 1'b1)
                seen_render_ovr = 1'b1;
            if (dut.u_sms_vdp_regs.r_status_ovr == 1'b1)
                seen_status_ovr = 1'b1;
            if (dut.u_sms_vdp_regs.r_status_col == 1'b1)
                seen_status_col = 1'b1;
            // The live status flags (the ctrl port itself shows the byte the last read latched)
            if ((({dut.u_sms_vdp_regs.r_status_vblank, dut.u_sms_vdp_regs.r_status_ovr,
                   dut.u_sms_vdp_regs.r_status_col, 5'b0} & expect_status_bus_mask[7:0]) == expect_status_bus_value_bits[7:0]))
                seen_status_bus_value_match = 1'b1;
            if (dut.w_vdp_ctrl_rd == 1'b1) begin
                seen_any_status_read = 1'b1;
                seen_status_col_read = 1'b1;
                last_status_read_value = dut.u_sms_vdp_regs.r_last_ctrl_status_read;
            end
            if (seen_any_status_read && ((dut.u_sms_vdp_regs.r_last_ctrl_status_read & expect_status_read_mask[7:0]) == expect_status_read_value_bits[7:0]))
                seen_status_read_value_match = 1'b1;
            if (seen_any_status_read)
                last_status_read_value = dut.u_sms_vdp_regs.r_last_ctrl_status_read;
            if (seen_status_col_read && (dut.u_sms_vdp_regs.r_status_col == 1'b0))
                seen_status_col_cleared = 1'b1;
            if (seen_any_status_read && (dut.u_sms_vdp_regs.r_status_ovr == 1'b0))
                seen_status_ovr_cleared = 1'b1;

            if (expect_pixel && (dut.w_h_count == expect_pixel_h[10:0]) && (dut.w_v_count == expect_pixel_v[10:0])) begin
                seen_pixel_sample = 1'b1;
                last_pixel_r = int'(vga_r);
                last_pixel_g = int'(vga_g);
                last_pixel_b = int'(vga_b);
            end

            if (expect_line_int_check) begin
                if ((vga_vsync == 1'b0) && (prev_vsync_li == 1'b1)) begin
                    if (!line_int_active)
                        line_int_active = 1'b1;
                    else
                        line_int_frames_seen = line_int_frames_seen + 1;
                end
                if (line_int_active && (line_int_frames_seen < expect_line_int_frames) &&
                    (dut.u_sms_vdp_render.r_line_int == 1'b1)) begin
                    line_int_pulse_count = line_int_pulse_count + 1;
                end
                prev_vsync_li = vga_vsync;
            end

            if (dut.w_line_int_n == 1'b0)
                seen_cpu_line_int = 1'b1;

        end

        if (!(seen_fetch_0000 && seen_fetch_0001)) begin
            $fatal(1, "FAIL: Timed out waiting for ROM fetch at 0x0000/0x0001.");
        end

        $display("INFO: sim_cycles=%0d hsync_edges=%0d vsync_edges=%0d", sim_cycles, hsync_edges, vsync_edges);
        if ((hsync_edges == 0) || (vsync_edges == 0)) begin
            $fatal(1, "FAIL: Video outputs did not toggle as expected.");
        end
        if (expect_render_ovr && !seen_render_ovr) begin
            $fatal(1, "FAIL: Expected renderer sprite overflow pulse was never observed.");
        end
        if (expect_status_ovr && !seen_status_ovr) begin
            $fatal(1, "FAIL: Expected sprite overflow status bit was never observed.");
        end
        if (expect_status_col && !seen_status_col) begin
            $fatal(1, "FAIL: Expected sprite collision status bit was never observed.");
        end
        if (expect_status_col_clear && !seen_status_col_read) begin
            $fatal(1,
                   "FAIL: Expected a ctrl-port status read (needed to clear collision) was never observed.");
        end
        if (expect_status_col_clear && !seen_status_col_cleared) begin
            $fatal(1, "FAIL: Expected sprite collision status bit to clear after ctrl-port read.");
        end
        if (expect_status_ovr_clear && !seen_any_status_read) begin
            $fatal(1,
                   "FAIL: Expected a ctrl-port status read (needed to clear overflow) was never observed.");
        end
        if (expect_status_ovr_clear && !seen_status_ovr_cleared) begin
            $fatal(1, "FAIL: Expected sprite overflow status bit to clear after ctrl-port read.");
        end
        if (expect_status_read && !seen_any_status_read) begin
            $fatal(1, "FAIL: Expected ctrl-port status read was never observed.");
        end
        if (expect_status_read_value && !seen_status_read_value_match) begin
            $fatal(1,
                   "FAIL: Expected ctrl-port status read masked by 0x%02x to equal 0x%02x (last=0x%02x).",
                   expect_status_read_mask[7:0],
                   expect_status_read_value_bits[7:0],
                   last_status_read_value[7:0]);
        end
        if (expect_status_bus_value && !seen_status_bus_value_match) begin
            $fatal(1,
                   "FAIL: Expected live ctrl-port status byte masked by 0x%02x to equal 0x%02x.",
                   expect_status_bus_mask[7:0],
                   expect_status_bus_value_bits[7:0]);
        end
        if (expect_pixel && !seen_pixel_sample) begin
            $fatal(1, "FAIL: Expected pixel sample at h=%0d v=%0d was never observed.",
                   expect_pixel_h, expect_pixel_v);
        end
        if (expect_pixel && seen_pixel_sample &&
            ((last_pixel_r != expect_pixel_r) || (last_pixel_g != expect_pixel_g) || (last_pixel_b != expect_pixel_b))) begin
            $fatal(1,
                   "FAIL: Pixel at h=%0d v=%0d = (%0d,%0d,%0d), expected (%0d,%0d,%0d).",
                   expect_pixel_h, expect_pixel_v,
                   last_pixel_r, last_pixel_g, last_pixel_b,
                   expect_pixel_r, expect_pixel_g, expect_pixel_b);
        end

        if (expect_line_int_check && !line_int_active) begin
            $fatal(1, "FAIL: Line-interrupt counting window never started (no vsync edge observed).");
        end
        if (expect_line_int_check && (line_int_frames_seen < expect_line_int_frames)) begin
            $fatal(1, "FAIL: Line-interrupt counting window incomplete (%0d/%0d frames).",
                   line_int_frames_seen, expect_line_int_frames);
        end
        if (expect_line_int_check && (line_int_pulse_count != expect_line_int_total)) begin
            $fatal(1,
                   "FAIL: Line interrupt pulse count = %0d, expected %0d over %0d frames.",
                   line_int_pulse_count, expect_line_int_total, expect_line_int_frames);
        end
        if (expect_no_cpu_line_int && seen_cpu_line_int) begin
            $fatal(1, "FAIL: CPU-visible line interrupt (w_line_int_n) asserted despite IE1=0.");
        end
        if ({sd_cs_n, sd_clk, sd_mosi} !== 3'b101) begin
            $fatal(1, "FAIL: SD interface not parked in SPI idle.");
        end

        $display("PASS: ROM fetch observed and video outputs toggled.");

        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    sms dut
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_clk       ( clk          ), // [ 1] System clock
        .i_rst_n      ( rst_n         ), // [ 1] Active-low asynchronous reset
        //-----------------------------//------------------------------------------------
        // Board I/O Signals           // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_leds      ( leds         ), // [ 4] LEDs
        .i_ckey      ( ckey         ), // [ 4] Keypad keys
        .o_dig       ( dig          ), // [ 4] 7-segment display digits
        .o_seg       ( seg          ), // [ 8] 7-segment display segments
        .o_beep      ( beep         ), // [ 1] Beep signal
        .o_audio_level (            ), // [ 6] PSG mix (unused here)
        //-----------------------------//------------------------------------------------
        // VGA signals                 // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_vga_hsync ( vga_hsync    ), // [ 1] VGA horizontal sync (active-low)
        .o_vga_vsync ( vga_vsync    ), // [ 1] VGA vertical sync (active-low)
        .o_vga_r     ( vga_r_pins   ), // [ 5] VGA red resistor ladder
        .o_vga_g     ( vga_g_pins   ), // [ 6] VGA green resistor ladder
        .o_vga_b     ( vga_b_pins   ), // [ 5] VGA blue resistor ladder
        .o_sd_mosi   ( sd_mosi      ), // [ 1] SD SPI MOSI
        .o_sd_cs_n   ( sd_cs_n      ), // [ 1] SD SPI chip select
        .i_sd_miso   ( sd_miso      ), // [ 1] SD SPI MISO
        .o_sd_clk    ( sd_clk       )); // [ 1] SD SPI clock

endmodule : sms_fpga_top_tb

`default_nettype wire
