//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_zedboard_tb.sv
//  Module:      ps1_zedboard_tb
//  Description:
//      The bench (Verilator) for ps1_zedboard_top, built with hvl/ps1_zedboard_ps7_model.sv in
//      place of the PS7 (an AXI memory with random latency on each of HP0 and HP1; VRAM is
//      on HP1, FEAT-091) and the behavioural clocks.
//      The demo's BIOS image (+BIOS_HEX=<file>, one 64-bit word a line) is preloaded at
//      the BIOS's DDR address (0120_0000h), as ps7_program.tcl does on the board; or, with
//      +SD_BIOS (FEAT-084), nothing is preloaded and the SD card holds a PS1 image (the
//      BIOS, then the disc): zedboard_sd_loader must have loaded it by the time the PS1
//      leaves reset, the disc must start at its o_next_blk, and +BIOS_CHECK=<file> (the
//      same format) must then match the DDR word for word.
//      Then:
//        * once the display is on and two more frames have passed, one VGA frame's
//          640 x 480 visible pixels (the 4-bit pins) go to +FRAME=<file> as a PPM;
//        * the samples the codec clock takes from the SPU are written, one a line
//          (left right, decimal), to +AUDIO=<file> until +SAMPLES=<n> (default 6000)
//          have arrived; at least a tenth must be non-zero;
//        * a modelled codec acknowledges every I2C byte: the codec setup must have
//          finished (LD2 on, LD3 off) by the end;
//        * +PAD1=<hex> plugs a controller in with those buttons held, +PAD2=<hex> a
//          second one (zedboard_usb_pad's order: Start Select R L X Y A B Right Left
//          Down Up); they are forced in after the USB host, which has its own benches.
//          The demo must then have read exactly those buttons through the PS1's
//          controller ports; without them it must have found the ports empty (+NOPADS
//          leaves this out, for a program that does not read them);
//        * +SD_IMAGE=<file> is the SD card's image (tg16_sd_card_model): a disc alone, or
//          with +SD_BIOS a PS1 image;
//        * +BTNC presses the reset button, for 10 PS1 clocks each time, in the middle of:
//          the SD card's writes (with +SD_BIOS), a PS1 write to main or sound RAM, the
//          VRAM clear that follows, and a VRAM read. The DDR model is not reset, as the
//          PS is not. The picture, the sound and the counters are taken after the last;
//        * fails on an AXI error or timeout in ps1_ddr or ps1_vram_ddr (LD4), an SPU
//          frame overrun or a scan-out line that came late (LD5), a VGA
//          line other than 800 clocks, or no finish within +MAX_CYCLES (default 8 M
//          PS1 clocks).
//        * the performance counters (FEAT-087) run for a window of 600,000 PS1 clocks
//          (about a frame) from the demo's first DMA (its frame loop), started, stopped and read through the PS's
//          EMIO GPIO as sw/ps1_perf.tcl does. The clocks, the AXI address handshakes
//          and the main port's acknowledgements must equal the bench's own tally of
//          that window; the access classes must add up to those acknowledgements (and
//          CPU reads, CPU writes and DMA writes must be among them, unless +ANY_CLASSES:
//          the CD demo's window has only fetches and DMA), the
//          DMA channels to the DMA's clocks, and no access may take under 2 clocks;
//          the read cache's hits and fills must add up to the reads (within 2, for the
//          window's ends), with some of each. HP1's address handshakes must equal the
//          bench's tally too, with no scan-out line late; VRAM's reads, fills and the
//          GPU's waiting clocks are printed.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_zedboard_tb;

    logic        clk_100 = 1'b0;
    logic        btn_c = 1'b0, btn_done = 1'b0;
    always #5 clk_100 = !clk_100;

    wire  [7:0]  led;
    wire  [3:0]  vga_r, vga_g, vga_b;
    wire         vga_hs, vga_vs;
    wire         sw6 = $test$plusargs("sw6");    // The scanlines
    wire         ac_mclk, ac_bclk, ac_lrclk, ac_sdata, ac_adr0, ac_adr1;
    tri1         ac_scl, ac_sda;                // board pull-ups
    wire         sd_cs, sd_mosi, sd_miso, sd_sclk;

    // The codec's I2C side: acknowledges every byte (pulls SDA low through the ninth
    // clock of each byte after a START), so adau1761_out can finish its setup
    logic        ack_low = 1'b0;
    int          i2c_bit = 0;
    assign ac_sda = ack_low ? 1'b0 : 1'bz;
    always @(negedge ac_sda) if (ac_scl) i2c_bit = 0;          // START
    always @(posedge ac_scl) i2c_bit++;
    always @(negedge ac_scl) ack_low = (i2c_bit % 9 == 8);

    ps1_zedboard_top #(.CODEC_WAIT(1000)) u_top (
        .i_clk_100  ( clk_100   ), .i_btn_c    ( btn_c     ), .i_sw0 ( 1'b0 ), .i_sw1 ( 1'b0 ), .i_sw5 ( 1'b0 ), .i_sw6 ( sw6 ), .i_btn_u ( 1'b0 ), .i_btn_d ( 1'b0 ), .o_led      ( led       ),
        .o_vga_r    ( vga_r     ), .o_vga_g    ( vga_g     ), .o_vga_b    ( vga_b     ),
        .o_vga_hs   ( vga_hs    ), .o_vga_vs   ( vga_vs    ),
        .o_ac_mclk  ( ac_mclk   ), .o_ac_bclk  ( ac_bclk   ), .o_ac_lrclk ( ac_lrclk  ),
        .o_ac_sdata ( ac_sdata  ), .o_ac_adr0  ( ac_adr0   ), .o_ac_adr1  ( ac_adr1   ),
        .io_ac_scl  ( ac_scl    ), .io_ac_sda  ( ac_sda    ),
        .io_usb1_dp (           ), .io_usb1_dn (           ), .io_usb2_dp (           ),
        .io_usb2_dn (           ),
        .o_sd_cs    ( sd_cs     ), .o_sd_mosi  ( sd_mosi   ), .i_sd_miso  ( sd_miso   ),
        .o_sd_sclk  ( sd_sclk   ));

    // The SD card: the disc image +SD_IMAGE=<file>, else a card with no image on it
    tg16_sd_card_model u_card (
        .cs ( sd_cs ), .sclk ( sd_sclk ), .mosi ( sd_mosi ), .miso ( sd_miso ), .i_replug ( 1'b0 ),
        .o_reads ( ), .o_bad_adr ( ), .o_setups ( ), .o_cuts ( ));

    wire         clk     = u_top.w_clk;
    wire         clk_aud = u_top.w_clk_aud;
    wire         clk_vga = u_top.w_clk_vga;
    wire         de      = u_top.u_scanlines.o_de;  // the pins' DE: the scanlines delay the picture a clock
    wire         pic_on  = !u_top.u_ps1.u_ps1_gpu.u_scanout.r_off;

    //-----------------------------------------------------------------------------------
    // The BIOS image into the modelled DDR
    //-----------------------------------------------------------------------------------
    localparam int BIOS_WORD = (32'h0120_0000 - 32'h0100_0000) >> 3;
    logic [63:0] bios [0:65535];
    string       bios_hex, frame_path, audio_path;
    int          max_cycles = 8_000_000, want_samples = 6000, n_frames = 1;
    initial begin
        if (!$value$plusargs("BIOS_HEX=%s", bios_hex) && !$test$plusargs("SD_BIOS"))
            $fatal(1, "+BIOS_HEX=<file> missing (or +SD_BIOS)");
        if (!$value$plusargs("FRAME=%s", frame_path)) frame_path = "frame.ppm";
        if (!$value$plusargs("AUDIO=%s", audio_path)) audio_path = "audio.txt";
        void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
        void'($value$plusargs("SAMPLES=%d", want_samples));
        void'($value$plusargs("FRAMES=%d", n_frames));
        fd_audio = $fopen(audio_path, "w");
        if (bios_hex != "") begin
            for (int i = 0; i < 65536; i++) bios[i] = 64'd0;
            $readmemh(bios_hex, bios);
            #1;
            for (int i = 0; i < 65536; i++) u_top.u_ps7.u_mem.mem[BIOS_WORD + i] = bios[i];
        end
    end

    //-----------------------------------------------------------------------------------
    // The reset button (+BTNC)
    //-----------------------------------------------------------------------------------
    task automatic press(input string what);
        $display("ps1_zedboard_tb: BTNC in %s at cycle %0d", what, cycles);
        btn_c = 1'b1;
        repeat (10) @(negedge clk);
        btn_c = 1'b0;
        repeat (10) @(negedge clk);
    endtask
    initial begin
        if ($test$plusargs("BTNC")) begin
            if ($test$plusargs("SD_BIOS")) begin
                repeat (3) begin                // not the first burst
                    do @(negedge clk); while (!(u_top.w_wr_sel && u_top.w_wvalid && !u_top.w_wlast));
                    do @(negedge clk); while (u_top.w_wr_busy);
                end
                do @(negedge clk); while (!(u_top.w_wr_sel && u_top.w_wvalid && !u_top.w_wlast));
                press("the SD card's write burst");
            end
            do @(negedge clk); while (!(u_top.w_ps1_rst_n && u_top.w_wvalid));
            press("a PS1 write");
            do @(negedge clk); while (!(u_top.v_wvalid && !u_top.v_wlast));
            press("the VRAM clear");
            do @(negedge clk); while (!(u_top.w_ps1_rst_n && u_top.v_rvalid && !u_top.v_rlast));
            press("a VRAM read");
        end
        btn_done = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Controllers, and what the demo read (its PADS words, main RAM 6000h)
    //-----------------------------------------------------------------------------------
    localparam int PADS_WORD = 32'h6000 >> 3;
    logic [11:0]  pad1 = '0, pad2 = '0;
    logic         has1 = 1'b0, has2 = 1'b0;
    initial begin
        has1 = $value$plusargs("PAD1=%h", pad1) != 0;
        has2 = $value$plusargs("PAD2=%h", pad2) != 0;
        force u_top.w_p1          = pad1;
        force u_top.w_p2          = pad2;
        force u_top.w_usb_present = {has2, has1};
        force u_top.w_two         = has1 && has2;
    end
    function automatic logic [31:0] want_pad(input logic has, input logic [11:0] b);
        return !has ? 32'hFFFF_FFFF : {16'd0, b[6], b[4], b[5], b[7], b[9], b[8], 2'b00, b[2], b[1], b[3],
                                       b[0], b[11], 2'b00, b[10]};
    endfunction

    //-----------------------------------------------------------------------------------
    // VGA (on the pixel clock): line length, and one frame to a PPM
    //-----------------------------------------------------------------------------------
    int          errors = 0, cycles = 0, frames_on = 0, h_cnt = 0, px = 0, n_saved = 0;
    logic        line_ok = 1'b0, hs_q = 1'b1, vs_q = 1'b1, captured = 1'b0, capturing = 1'b0;
    int          fd_frame;
    always @(posedge clk_vga) begin
        h_cnt++;
        if (!btn_done || !u_top.w_ps1_rst_n) line_ok = 1'b0;    // a reset cuts a line short
        if (hs_q && !vga_hs) begin
            if (pic_on && line_ok && h_cnt != 800) begin
                errors++; $display("ERROR: VGA line of %0d clocks at cycle %0d", h_cnt, cycles);
            end
            h_cnt = 0;
            line_ok = 1'b1;             // the next line is a whole one
        end
        if (vs_q && !vga_vs) begin
            if (capturing) begin
                $fclose(fd_frame);
                capturing = 1'b0;
                n_saved++;
                captured  = (n_saved >= n_frames);
                if (px != 640 * 480) begin
                    errors++; $display("ERROR: frame of %0d visible pixels", px);
                end
                $display("ps1_zedboard_tb: frame %0d written at cycle %0d", n_saved, cycles);
            end
            if (pic_on && btn_done) frames_on++;
            // The third frame with the picture on (+FRAMES=n: n frames from there, the
            // later ones to <FRAME>.1, .2, ...)
            if (frames_on >= 3 && !captured) begin
                fd_frame  = $fopen(n_saved == 0 ? frame_path : $sformatf("%s.%0d", frame_path, n_saved), "w");
                $fwrite(fd_frame, "P3\n640 480\n15\n");
                capturing = 1'b1;
                px = 0;
            end
        end
        if (capturing && de) begin
            $fwrite(fd_frame, "%0d %0d %0d\n", vga_r, vga_g, vga_b);
            px++;
        end
        hs_q = vga_hs;
        vs_q = vga_vs;
    end

    //-----------------------------------------------------------------------------------
    // Performance counters, through the GPIO model as xsdb reaches them on the board
    //-----------------------------------------------------------------------------------
    localparam int NPF = 36;
    longint      pf_clk = 0, pf_ar = 0, pf_aw = 0, pf_ack = 0, pf_var = 0, pf_vaw = 0;
    logic [31:0] pf [0:NPF-1];
    logic        pf_done = 1'b0;
    always @(posedge clk) begin                 // the bench's tally of the window
        if (u_top.u_perf.r_run && !u_top.u_perf.r_run_q) begin
            pf_clk = 0; pf_ar = 0; pf_aw = 0; pf_ack = 0; pf_var = 0; pf_vaw = 0;
        end else if (u_top.u_perf.r_run) begin
            pf_clk++;
            if (u_top.w_arvalid && u_top.w_arready) pf_ar++;
            if (u_top.w_awvalid && u_top.w_awready) pf_aw++;
            if (u_top.w_mem_ack) pf_ack++;
            if (u_top.v_arvalid && u_top.v_arready) pf_var++;
            if (u_top.v_awvalid && u_top.v_awready) pf_vaw++;
        end
    end
    initial begin
        wait (btn_done);
        wait (u_top.w_perf[1] === 1'b1);        // the DMA owns the bus: the frame loop
        @(posedge clk);
        #3 u_top.u_ps7.r_gpio[8] = 1'b1;        // run
        repeat (600000) @(posedge clk);
        #3 u_top.u_ps7.r_gpio[8] = 1'b0;        // freeze
        repeat (6) @(posedge clk);              // through the synchroniser
        for (int c = 0; c < NPF; c++) begin
            #3 u_top.u_ps7.r_gpio[7:0] = 8'(c);
            do @(posedge clk); while (u_top.w_gpio_pl[63:56] != 8'(c));
            @(posedge clk);
            pf[c] = u_top.w_gpio_pl[31:0];
            if (u_top.w_gpio_pl[47:40] != 8'(NPF) || u_top.w_gpio_pl[32]) begin
                errors++; $display("ERROR: counters: pick %0d status %h", c, u_top.w_gpio_pl[63:32]);
            end
        end
        $display("counters: %0d clocks; fetch %0d/%0d, CPU read %0d/%0d, CPU write %0d/%0d, DMA read %0d/%0d, DMA write %0d/%0d, BIOS %0d/%0d, AR %0d, AW %0d, cache hits %0d fills %0d",
                 pf[0], pf[1], pf[2], pf[3], pf[4], pf[5], pf[6], pf[7], pf[8], pf[9], pf[10],
                 pf[11], pf[12], pf[26], pf[27], pf[28], pf[29]);
        $display("counters: VRAM reads %0d, fills %0d, GPU waiting %0d clocks, late lines %0d, HP1 AR %0d, AW %0d",
                 pf[30], pf[31], pf[32], pf[33], pf[34], pf[35]);
        if (pf[34] != 32'(pf_var) || pf[35] != 32'(pf_vaw) || pf[33] != 0) begin
            errors++; $display("ERROR: counters: HP1 AR %0d AW %0d late %0d, the bench counted %0d %0d 0",
                               pf[34], pf[35], pf[33], pf_var, pf_vaw);
        end
        begin
            longint rd, mc;
            rd = longint'(pf[1]) + longint'(pf[3]) + longint'(pf[7]);
            mc = longint'(pf[28]) + longint'(pf[29]);
            if (mc > rd + 2 || mc + 2 < rd || pf[28] == 0 || pf[29] == 0) begin
                errors++; $display("ERROR: counters: %0d cache hits and %0d fills for %0d reads",
                                   pf[28], pf[29], rd);
            end
        end
        if (pf[0] != 32'(pf_clk) || pf[26] != 32'(pf_ar) || pf[27] != 32'(pf_aw)) begin
            errors++; $display("ERROR: counters: clocks %0d AR %0d AW %0d, the bench counted %0d %0d %0d",
                               pf[0], pf[26], pf[27], pf_clk, pf_ar, pf_aw);
        end
        if (pf[1] + pf[3] + pf[5] + pf[7] + pf[9] != 32'(pf_ack) ||
            (!$test$plusargs("ANY_CLASSES") && (pf[3] == 0 || pf[5] == 0 || pf[9] == 0))) begin
            errors++; $display("ERROR: counters: the classes add up to %0d accesses, the bench saw %0d",
                               pf[1] + pf[3] + pf[5] + pf[7] + pf[9], pf_ack);
        end
        if (pf[16] + pf[17] + pf[18] + pf[19] + pf[20] + pf[21] + pf[22] != pf[15]) begin
            errors++; $display("ERROR: counters: the DMA channels add up to %0d clocks, not %0d",
                               pf[16] + pf[17] + pf[18] + pf[19] + pf[20] + pf[21] + pf[22], pf[15]);
        end
        for (int k = 1; k <= 11; k += 2)
            if (pf[k + 1] < 2 * pf[k]) begin
                errors++; $display("ERROR: counters: class %0d, %0d accesses in %0d clocks", k, pf[k], pf[k + 1]);
            end
        pf_done = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // The BIOS from the SD card (+SD_BIOS, FEAT-084): checked as the PS1 leaves reset
    //-----------------------------------------------------------------------------------
    logic [63:0] bios_want [0:65535];
    initial begin
        string check_hex, line;
        int    n_want, bad, fd;
        n_want = 0; bad = 0;
        if ($test$plusargs("SD_BIOS")) begin
            if ($value$plusargs("BIOS_CHECK=%s", check_hex)) begin
                $readmemh(check_hex, bios_want);
                fd = $fopen(check_hex, "r");                // its words: one a line
                while ($fgets(line, fd) > 0) if (line.len() > 1) n_want++;
                $fclose(fd);
            end
            wait (u_top.w_ps1_rst_n === 1'b1);
            for (int i = 0; i < n_want; i++)
                if (u_top.u_ps7.u_mem.mem[BIOS_WORD + i] !== bios_want[i]) begin
                    if (bad < 3) $display("ERROR: BIOS word %0d is %h, the card's %h", i,
                                          u_top.u_ps7.u_mem.mem[BIOS_WORD + i], bios_want[i]);
                    bad++;
                end
            $display("ps1_zedboard_tb: the PS1 leaves reset at cycle %0d; the card: loaded %b, none %b, error %b (code %0d), DDR write error %b; disc from block %0d; BIOS %0d of %0d words as the card's",
                     cycles, u_top.w_ld_loaded, u_top.w_ld_none, u_top.w_ld_err, u_top.w_ld_code,
                     u_top.w_wr_err, u_top.r_disc_base, n_want - bad, n_want);
            if (!u_top.w_ld_loaded || u_top.w_ld_err || u_top.w_wr_err) begin
                errors++; $display("ERROR: the SD card's PS1 image was not loaded");
            end
            if (u_top.r_disc_base != u_top.w_ld_next || u_top.r_disc_base == 0) begin
                errors++; $display("ERROR: the disc starts at block %0d, the loader's next is %0d",
                                   u_top.r_disc_base, u_top.w_ld_next);
            end
            if (bad != 0 || n_want == 0) errors++;
        end
    end

    // Errors the LEDs show, and the cycle limit (PS1 clocks)
    always @(posedge clk) begin
        cycles++;
        if (led[4]) begin $display("FAIL: ps1_ddr or ps1_vram_ddr reports an AXI error or timeout"); $finish; end
        if (led[5]) begin
            $display("FAIL: an SPU frame overran (%b), or a scan-out line came late (%b) at cycle %0d",
                     u_top.w_spu_late, u_top.r_late_sync[1], cycles);
            $finish;
        end
        if (cycles >= max_cycles) begin
            $display("FAIL: %0d cycles: frame %s, %0d samples", cycles,
                     captured ? "captured" : "not captured", samples);
            $finish;
        end
    end

    //-----------------------------------------------------------------------------------
    // Audio, as the codec clock takes it
    //-----------------------------------------------------------------------------------
    int          samples = 0, loud = 0, fd_audio;
    logic        tgl_q = 1'b0;
    always @(posedge clk_aud) begin
        if (u_top.r_tgl_q != tgl_q && btn_done) begin   // a new sample went into r_left/r_right
            samples++;
            $fwrite(fd_audio, "%0d %0d\n", u_top.r_left, u_top.r_right);
            if (u_top.r_left != 0 || u_top.r_right != 0) loud++;
        end
        tgl_q = u_top.r_tgl_q;
        if (samples >= want_samples && captured) begin
            $fclose(fd_audio);
            if (sw6 && led != 8'h0F) begin         // Half way, as the scanlines start
                errors++; $display("ERROR: the LEDs show %b, not the scanlines' level", led);
            end
            if (!sw6 && (!led[2] || led[3])) begin
                errors++; $display("ERROR: the codec setup did not finish (LD2 %b, LD3 %b)", led[2], led[3]);
            end
            if (loud * 10 < samples) begin
                errors++; $display("ERROR: only %0d of %0d samples are not silent", loud, samples);
            end
            if (!$test$plusargs("NOPADS") && u_top.u_ps7.u_mem.mem[PADS_WORD] != {want_pad(has2, pad2), want_pad(has1, pad1)}) begin
                errors++; $display("ERROR: the demo read pads %h, expected %h %h",
                                   u_top.u_ps7.u_mem.mem[PADS_WORD], want_pad(has2, pad2), want_pad(has1, pad1));
            end
            if (!pf_done) begin
                errors++; $display("ERROR: the counters' window had not been read");
            end
            if (errors == 0)
                $display("PASS: ps1_zedboard_tb: %0d samples (%0d not silent) in %s, %0d cycles",
                         samples, loud, audio_path, cycles);
            else
                $display("FAIL: ps1_zedboard_tb: %0d errors", errors);
            $finish;
        end
    end

endmodule
`default_nettype wire
