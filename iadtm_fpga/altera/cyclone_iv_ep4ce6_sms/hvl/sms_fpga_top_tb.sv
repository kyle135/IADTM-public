`timescale 1ns/1ps
`default_nettype none

module sms_fpga_top_tb;

    string vcd_path;
    int    vcd_depth;
    bit    vcd_enable;

    logic        clk;
    logic        rstn;
    wire [3:0]   leds;
    logic [3:0]  ckey;
    wire [3:0]   dig;
    wire [7:0]   seg;
    wire         beep;
    wire         vga_hsync;
    wire         vga_vsync;
    wire [7:0]   vga_r;
    wire [7:0]   vga_g;
    wire [7:0]   vga_b;



    always #10 clk = ~clk;

    // Shared flag: FRAME_CAPTURE sets this when all frames are written
    bit g_frames_done = 1'b0;

    //-----------------------------------------------------------------------------------
    // VGA frame capture BFM
    //   Activated by +cap_frames=N  (0 = disabled, default)
    //   Output directory:  +frame_dir=path  (default sw/out)
    //   PPM files: {frame_dir}/sms_frame_0.ppm ... sms_frame_N-1.ppm
    //-----------------------------------------------------------------------------------
    initial begin : FRAME_CAPTURE
        integer      fd;
        integer      max_frames;
        integer      frame_cnt;
        integer      px_written;
        string       frame_dir;
        string       fname;
        logic        prev_vsync;

        max_frames = 0;
        void'($value$plusargs("cap_frames=%0d", max_frames));
        frame_dir  = "sw/out";
        void'($value$plusargs("frame_dir=%s", frame_dir));

        if (max_frames > 0) begin
            fd         = 0;
            frame_cnt  = 0;
            px_written = 0;
            prev_vsync = 1'b1;

            @(posedge rstn);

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
                end

                // Active pixel: write R G B to PPM
                if (dut.w_active_video === 1'b1 && fd != 0) begin
                        $fwrite(fd, "%0d %0d %0d ", vga_r, vga_g, vga_b);
                    px_written = px_written + 1;
                    if (px_written % 640 == 0) $fwrite(fd, "\n");
                end

                // Falling edge of vsync → frame data done, close file
                if (vga_vsync === 1'b0 && prev_vsync === 1'b1 && fd != 0) begin
                    $fclose(fd);
                    fd = 0;
                    $display("INFO: wrote %s (%0d px)", fname, px_written);
                    frame_cnt = frame_cnt + 1;
                    if (frame_cnt >= max_frames) break;
                end

                prev_vsync = vga_vsync;
            end

            $display("INFO: FRAME_CAPTURE done (%0d frames)", frame_cnt);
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
        bit prev_hsync;
        bit prev_vsync;
        int hsync_edges;
        int vsync_edges;

        clk      = 1'b0;
        rstn     = 1'b0;
        ckey     = 4'hF;
        seen_fetch_0000 = 1'b0;
        seen_fetch_0001 = 1'b0;
        prev_hsync = 1'b0;
        prev_vsync = 1'b0;
        hsync_edges = 0;
        vsync_edges = 0;

        sim_cycles = 600000;
        void'($value$plusargs("sim_cycles=%d", sim_cycles));

        repeat (20) @(posedge clk);
        rstn = 1'b1;
        prev_hsync = vga_hsync;
        prev_vsync = vga_vsync;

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

            if ((dut.w_cpu_mreq_n == 1'b0) && (dut.w_cpu_rd_n == 1'b0)) begin
                if (dut.w_cpu_adr == 16'h0000)
                    seen_fetch_0000 = 1'b1;

                if (dut.w_cpu_adr == 16'h0001)
                    seen_fetch_0001 = 1'b1;
            end

        end

        if (!(seen_fetch_0000 && seen_fetch_0001)) begin
            $fatal(1, "FAIL: Timed out waiting for ROM fetch at 0x0000/0x0001.");
        end

        $display("INFO: sim_cycles=%0d hsync_edges=%0d vsync_edges=%0d", sim_cycles, hsync_edges, vsync_edges);
        if ((hsync_edges == 0) || (vsync_edges == 0)) begin
            $fatal(1, "FAIL: Video outputs did not toggle as expected.");
        end

        $display("PASS: ROM fetch observed and video outputs toggled.");

        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    sms_fpga_top dut
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_clk       ( clk          ), // [ 1] System clock
        .i_rstn      ( rstn         ), // [ 1] Active-low asynchronous reset
        //-----------------------------//------------------------------------------------
        // Board I/O Signals           // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_leds      ( leds         ), // [ 4] LEDs
        .i_ckey      ( ckey         ), // [ 4] Keypad keys
        .o_dig       ( dig          ), // [ 4] 7-segment display digits
        .o_seg       ( seg          ), // [ 8] 7-segment display segments
        .o_beep      ( beep         ), // [ 1] Beep signal
        //-----------------------------//------------------------------------------------
        // VGA signals                 // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_vga_hsync ( vga_hsync    ), // [ 1] VGA horizontal sync (active-low)
        .o_vga_vsync ( vga_vsync    ), // [ 1] VGA vertical sync (active-low)
        .o_vga_r     ( vga_r        ), // [ 8] VGA red (active-high)
        .o_vga_g     ( vga_g        ), // [ 8] VGA green (active-high)
        .o_vga_b     ( vga_b        )); // [ 8] VGA blue (active-high)

endmodule : sms_fpga_top_tb

`default_nettype wire
