//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_tb.sv
//  Module:      ss_qk7_tb
//  Description:
//      The whole Saturn image (ss/hdl/ss_qk7_top.sv), its test "BIOS" on a modelled SD card
//      (+SD_IMAGE), the DDR3 controller modelled (hvl/ddr3_mig_timed_model.sv).
//        +TEST=dual  the dual test (both SH-2s) passes; before that SW2 is pressed PRESSES
//                    times, each while a burst is in flight at one of the ports: no beat or
//                    answer may come to the console in reset, the card is read whole each
//                    time, and the test must still pass afterwards. The CD block's processor
//                    must then have found the disc behind the image
//        +TEST=vdp2  the first of Gate 5's four pictures: its CRC-32 is the reference model's
//                    (+CRC), and a frame at the DVI encoders is the console's, stretched to
//                    640 pixels, with black above and below, and the output stays in step
//        +TEST=backup  backup RAM on the card (+SD, a card that can be written; sw/cpu/backup.S,
//                    built with a short SAVE_QUIET and a fast card clock): each start checks
//                    the 32 KB the one before left, then fills them anew. Start 1 finds a blank
//                    file; its save must reach the card, only in the file's blocks. Between
//                    starts the memory is overwritten, so start 2 has the data from the card.
//                    SW2 then comes before start 2's save: it must be written before the card
//                    is read for start 3. Last, a start over JTAG, which must save nothing
//        +TEST=slblank  the slave SH-2's H-blank and V-blank interrupts (sw/cpu/slblank.S)
//        +TEST=listdma  two of the SCU's DMA transfers, one right after the other (sw/cpu/listdma.S)
//        +TEST=cd    the CD block asked by the SH-2 (Gate 10 step 5, sw/cpu/cd.S) with the disc
//                    +DISC (the image itself): the TOC, 4 sectors played and moved by the SCU's
//                    DMA as in the image, a sector put and got back
//        +TEST=cart  the RAM cartridge (Gate 12, sw/cpu/cart.S) chosen by the image (CART=4M):
//                    the test passes with that ID; likewise the area; then started over JTAG with bits 13:12 = 1,
//                    the 1 MB cartridge, and without them, none
//      All: the I2S has 64 bits a frame and 1298 clocks, no error at the memory port.
//      +PPM=<file> writes the frame that goes to DVI.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_tb;
    parameter int SD_HALF = 4, SAVE_QUIET = 25;
    localparam int PRESSES = 6;
    logic clk_50 = 1'b0, sw2_n = 1'b1, sw3_n = 1'b1;
    always #10 clk_50 = ~clk_50;

    wire d2_n, d3_n, d7_n, cs, mosi, miso, sclk, bck, din, lck, sck, tcp, tcn;
    wire [2:0] tdp, tdn;
    wire dp1, dn1, dp2, dn2;
    assign (weak1, weak0) dp1 = 1'b0, dn1 = 1'b0, dp2 = 1'b0, dn2 = 1'b0;
    logic miso_r, miso_w;
    bit   writable = 1'b0;                      // zedboard_sd_card_model's turn
    assign miso = writable ? miso_w : miso_r;
    int  sv_reads, sv_bad, sv_writes;
    int  sd_reads, sd_bad, sd_setups, sd_cuts;

    ss_qk7_top #(.SD_HALF(SD_HALF), .SAVE_QUIET(SAVE_QUIET)) dut (
        .i_clk_50(clk_50), .i_sw2_n(sw2_n), .i_sw3_n(sw3_n),
        .o_led_d2_n(d2_n), .o_led_d3_n(d3_n), .o_led_d7_n(d7_n),
        .o_tmds_clk_p(tcp), .o_tmds_clk_n(tcn), .o_tmds_d_p(tdp), .o_tmds_d_n(tdn),
        .io_usb1_dp(dp1), .io_usb1_dn(dn1), .io_usb2_dp(dp2), .io_usb2_dn(dn2),
        .o_sd_cs(cs), .o_sd_mosi(mosi), .i_sd_miso(miso), .o_sd_sclk(sclk),
        .o_i2s_sck(sck), .o_i2s_bck(bck), .o_i2s_din(din), .o_i2s_lck(lck),
        .ddr3_dq(), .ddr3_dqs_p(), .ddr3_dqs_n(), .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(),
        .ddr3_cas_n(), .ddr3_we_n(), .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(),
        .ddr3_dm(), .ddr3_odt());
    tg16_sd_card_model u_card (.cs(cs || writable), .sclk(sclk), .mosi(mosi), .miso(miso_r), .i_replug(1'b0),
        .o_reads(sd_reads), .o_bad_adr(sd_bad), .o_setups(sd_setups), .o_cuts(sd_cuts));

    zedboard_sd_card_model u_card_w (.i_cs(cs || !writable), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso_w),
        .o_reads(sv_reads), .o_bad_adr(sv_bad), .o_writes(sv_writes));

    int n_pass = 0, n_fail = 0;
    task automatic check(string what, bit ok, string detail = "");
        if (ok) n_pass++; else begin n_fail++; $display("[FAIL] %s %s", what, detail); end
    endtask

    // A big-endian longword of WRAM-H
    function automatic logic [31:0] wh(input logic [27:0] ofs);
        automatic logic [27:0] a = 28'h220_0000 + ofs;
        for (int i = 0; i < 4; i++)
            wh[8 * (3 - i) +: 8] = dut.u_mem.u_ddr3_mig.mem[24'(a >> 4)][8 * (int'(a[3:0]) + i) +: 8];
    endfunction

    // The memory port's answers while the console (and the loader) are in reset
    int n_stray = 0;
    always @(posedge dut.w_clk) if (!dut.r_run && dut.w_port_rst_n)
        if (dut.x0_rvalid || dut.x0_bvalid || dut.m1_rvalid || dut.m1_bvalid || dut.m2_rvalid || dut.m2_bvalid)
            n_stray++;

    // The console's frame as it goes into the scaler, the doubled lines that have dots
    logic [23:0] src [480][352];
    int  sx = 0, sy = 0, lines = 0, frames = 0, width = 0;
    bit  hold = 0, de_q = 0, vs_q = 1;
    always @(posedge dut.w_clk) begin
        if (dut.w_scan_de && dut.r_dot == 2'd1) begin
            if (!hold && sy < 480 && sx < 352) src[sy][sx] = dut.w_scan_rgb;
            sx++;
        end
        if (de_q && !dut.w_scan_de) begin if (!hold) width = sx; sx = 0; sy++; end
        if (vs_q && !dut.w_scan_vs) begin if (!hold) lines = sy; frames++; sy = 0; end
        de_q = dut.w_scan_de; vs_q = dut.w_scan_vs;
    end
    // The frame that goes to the encoders
    logic [23:0] out [480][640];
    int  ox = 0, oy = 0, resyncs = 0;
    bit  ode_q = 0, ovs_q = 1;
    event out_frame;
    always @(posedge dut.w_clk_25) begin
        if (dut.w_dvi_de && oy < 480 && ox < 640) out[oy][ox] = dut.w_dvi_rgb;
        if (dut.w_dvi_de) ox++;
        if (ode_q && !dut.w_dvi_de) begin
            if (ox != 640 && hold) check("a line of 640", 0, $sformatf("%0d", ox));
            ox = 0; oy++;
        end
        if (ovs_q && !dut.w_dvi_vs) begin if (oy == 480) -> out_frame; oy = 0; end
        if (dut.u_scaler.o_resync) resyncs++;
        ode_q = dut.w_dvi_de; ovs_q = dut.w_dvi_vs;
    end

    int  lck_n = 0, bck_n = 0, bck_frame = 0, lck_clk = 0, lck_clks = 0;
    logic lck_q = 1'b0;
    always @(posedge bck) bck_n++;
    always @(posedge lck) begin lck_n++; bck_frame = bck_n; bck_n = 0; end
    always @(posedge dut.w_clk) begin
        lck_q <= lck; lck_clk++;
        if (lck && !lck_q) begin lck_clks = lck_clk; lck_clk = 0; end
    end

    // Stops that found an access under way
    int n_inside = 0;
    bit stop_q = 0;
    always @(posedge dut.w_clk) begin
        if (dut.w_stop && !stop_q && (dut.u_guard0.r_rd != 0 || dut.u_guard0.r_b != 0 ||
            dut.u_guard1.r_rd != 0 || dut.u_guard1.r_b != 0 || dut.u_guard2.r_rd != 0 || dut.u_guard2.r_b != 0))
            n_inside++;
        stop_q = dut.w_stop;
    end

    task automatic dual();
        automatic bit met;
        for (int n = 0; n < PRESSES; n++) begin
            wait (dut.r_go);
            check("the card was read whole", sd_cuts == 0 && sd_bad == 0 && !dut.w_ld_err);
            #(5us + n * 7us);
            // At a read, an offered write or an unanswered one at port 0 (its writes are
            // single beats, address and data in one clock). The test may end first.
            met = 0;
            fork
                begin
                    case (n % 3)
                        0: wait (dut.u_guard0.r_rd != 0);
                        1: wait (dut.x0_awvalid);
                        default: wait (dut.u_guard0.r_b != 0);
                    endcase
                    met = 1;
                end
                #2ms;
            join_any
            disable fork;
            check("an access to press SW2 at", met, $sformatf("press %0d", n));
            sw2_n = 1'b0; #1us;
            check("SW2 stops the console", !dut.r_run && !dut.r_go);
            #200ns sw2_n = 1'b1;
        end
        // And while the card is read: the load ends, then there is another
        wait (dut.w_ld_we);
        sw2_n = 1'b0; #300ns sw2_n = 1'b1;
        wait (!dut.r_run);
        check("a load is not cut off", sd_cuts == 0);
        wait (dut.r_go);
        while (wh(28'h118) == 0 && wh(28'h11C) == 0) #10us;
        #10us;
        check("the dual test", wh(28'h118) == 1 && wh(28'h11C) == 0 && wh(28'h114) == 2,
              $sformatf("STAT_M %h STAT_S %h SDONE %0d", wh(28'h118), wh(28'h11C), wh(28'h114)));
        check("a stop fell inside an access", n_inside > 0);
        $display("%0d of %0d stops fell inside an access", n_inside, PRESSES + 1);
        // The CD block's processor, started as often: the disc behind the image, at its start (or still on the way: SEEK)
        wait (dut.w_cd_status[31:24] != 8'd0);
        check("the disc is found", (dut.w_cd_status == {8'd1, 24'd150} || dut.w_cd_status == {8'd4, 24'd150}) && dut.c_present, $sformatf("%h", dut.w_cd_status));
        check("nothing came to a console in reset", n_stray == 0, $sformatf("%0d clocks", n_stray));
    endtask

    task automatic vdp2();
        automatic logic [31:0] want;
        automatic int r0, bad = 0, lit = 0, top, f0;
        automatic logic [23:0] colours [logic [23:0]];
        automatic string s;
        if (!$value$plusargs("CRC=%h", want)) $fatal(1, "need +CRC");
        wait (dut.r_go);
        while (wh(28'h110) != 1) #100us;
        f0 = frames;                            // The frame under way may still be the last picture's
        wait (frames == f0 + 3);
        #100us;
        check("picture 1's CRC-32", dut.w_crc == want && wh(28'h110) == 1,
              $sformatf("%h, not %h; the picture is %0d", dut.w_crc, want, wh(28'h110)));
        r0 = resyncs;
        wait (sy == lines - 1);
        @(negedge dut.w_scan_de) hold = 1;
        @(out_frame);
        top = (480 - lines) / 2;
        check("224 or 240 lines, doubled, of 320 or 352", (lines == 448 || lines == 480) && (width == 320 || width == 352),
              $sformatf("%0d of %0d", lines, width));
        for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) begin
            automatic int step = (width * 6554) >> 6, pos = x * step, i = pos >> 16, f = (pos >> 8) & 255;
            automatic logic [23:0] a, b, w = '0;
            if (y >= top && y < top + lines) begin
                a = src[y - top][i]; b = (i + 1 >= width) ? a : src[y - top][i + 1];
                for (int c = 0; c < 3; c++)
                    w[8*c +: 8] = 8'((int'(a[8*c +: 8]) * 256 + (int'(b[8*c +: 8]) - int'(a[8*c +: 8])) * f) >>> 8);
            end
            if (out[y][x] !== w) begin
                if (bad < 4) $display("(%0d, %0d): %06x, not %06x", x, y, out[y][x], w);
                bad++;
            end
            if (w != 0) lit++;
            colours[w] = w;
        end
        check("the picture at the DVI encoders", bad == 0, $sformatf("%0d pixels differ", bad));
        check("the picture is not black", lit > 10000 && colours.size() > 3, $sformatf("%0d lit, %0d colours", lit, colours.size()));
        $display("%0d x %0d; %0d pixels lit, %0d colours", width, lines / 2, lit, colours.size());
        check("the output stays in step", resyncs == r0, $sformatf("%0d times put right", resyncs - r0));
        if ($value$plusargs("PPM=%s", s)) begin
            automatic int fd = $fopen(s, "wb");
            $fwrite(fd, "P6\n640 480\n255\n");
            for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++)
                $fwrite(fd, "%c%c%c", out[y][x][23:16], out[y][x][15:8], out[y][x][7:0]);
            $fclose(fd);
        end
    endtask

    // The card's file of backup RAM: the image's file at 0230_0000h
    int sv_blk = 0, n_outside = 0;
    always @(sv_writes) if (writable && sv_writes > 0 &&
        (u_card_w.wr_blk < sv_blk || u_card_w.wr_blk >= sv_blk + 64)) n_outside++;
    function automatic int file_diff();
        file_diff = 0;
        for (int i = 0; i < 16384; i++)
            if ({u_card_w.img[sv_blk * 512 + 2 * i], u_card_w.img[sv_blk * 512 + 2 * i + 1]} !== dut.u_core.u_backup.r_mem[i])
                file_diff++;
    endfunction
    function automatic logic [31:0] entry(input int at);
        for (int i = 0; i < 4; i++) entry[8 * i +: 8] = u_card_w.img[at + i];
    endfunction
    task automatic start_done(input int n);
        while (!(wh(28'h110) == n && wh(28'h10C) == 1) && !(wh(28'h10C) > 1)) #20us;
        check($sformatf("start %0d", n), wh(28'h110) == n && wh(28'h10C) == 1,
              $sformatf("STAT_M %h, number %0d, at %h read %h, due %h", wh(28'h10C), wh(28'h110), wh(28'h114), wh(28'h118), wh(28'h11C)));
        $display("start %0d done at %0t ns, %0d blocks written", n, $time, sv_writes);
    endtask
    task automatic sw2();
        sw2_n = 1'b0; #1us; sw2_n = 1'b1;
        #1us check("SW2 stops the console", !dut.r_go);
    endtask
    task automatic spoil();
        for (int i = 0; i < 16384; i++) dut.u_core.u_backup.r_mem[i] = 16'h5A5A;
    endtask
    task automatic backup();
        automatic int w0;
        for (int f = 0; f < 30; f++)
            if (entry(32 + 16 * f - 8 * 0) == 32'h0230_0000) sv_blk = entry(32 + 16 * f + 8);
        check("the image has the file", sv_blk > 0);
        for (int w = 1; w <= 2; w++) begin
            wait (dut.r_go);
            check("the file's 64 blocks", dut.w_sv_nblk == 64, $sformatf("%0d", dut.w_sv_nblk));
            check("the memory is the card's", file_diff() == 0, $sformatf("%0d words", file_diff()));
            start_done(w);
            if (w == 1) begin
                check("no save before the memory is quiet", sv_writes == 0);
                wait (dut.w_sv_count == 1 && !dut.w_sv_busy);
                check("one save of 64 blocks", sv_writes == 64, $sformatf("%0d", sv_writes));
                check("the card has the memory", file_diff() == 0, $sformatf("%0d words", file_diff()));
                #100us check("nothing more to save", !dut.w_sv_pend && !dut.w_sv_busy);
                sw2_n = 1'b0; #1us; spoil(); sw2_n = 1'b1;      // As a power cycle
                wait (dut.r_go == 1'b0);
            end
        end
        // SW2 with start 2's save still waiting
        check("start 2's save waits", dut.w_sv_pend && sv_writes == 64);
        w0 = sv_reads;
        sw2();
        wait (dut.w_sv_busy);
        wait (!dut.w_sv_busy);
        check("SW2 lets the save end before the card is read", sv_writes == 128 && sv_reads == w0,
              $sformatf("%0d written, %0d read", sv_writes, sv_reads - w0));
        check("the card has start 2's memory", file_diff() == 0);
        spoil();
        wait (dut.r_go);
        start_done(3);
        wait (dut.w_sv_count == 3 && !dut.w_sv_busy);
        check("three saves", sv_writes == 192 && !dut.w_sv_err);
        check("only the file's blocks were written", n_outside == 0, $sformatf("%0d outside", n_outside));
        check("the card's status", dut.w_status[31:20] == {4'b0001, 8'd3}, $sformatf("%h", dut.w_status));
        // Started over JTAG: what the DDR3 and the memory have, and no save
        force dut.w_remote = 64'h300;
        #2us force dut.w_remote = 64'h200;
        wait (dut.r_go);
        start_done(4);
        #(20ns * (2 ** SAVE_QUIET));
        check("a start over JTAG saves nothing", sv_writes == 192 && !dut.w_sv_pend);
        check("D3 is out with no card to read", d3_n);
        sw2_n = 1'b0; #2us;                     // The loader, in reset, must not hold this up
        check("SW2 stops a console started over JTAG", !dut.r_run);
        sw2_n = 1'b1;
        wait (dut.r_go);
        #1us;
    endtask

    bit [7:0] disc [1 << 21];
    // The CD's sound as it leaves the SCSP: the test disc's track 2 counts up on the left, its
    // complement is on the right. So each sample is known from the one before
    int          au_n = 0, au_bad = 0, au_tail = 0;
    logic [15:0] au_l = 0;
    always @(posedge dut.u_core.i_clk) if (test == "cd" && dut.w_smp_ce) begin
        if (au_n == 0) begin
            if (dut.w_snd_l == 16'd0 && dut.w_snd_r == 16'hFFFF) au_n = 1;
            else if (dut.w_snd_l != 0 || dut.w_snd_r != 0) au_bad++;
        end
        else if (au_tail == 0 && dut.w_snd_l == au_l + 16'd1 && dut.w_snd_r == ~dut.w_snd_l) begin au_n++; au_l = dut.w_snd_l; end
        else if (dut.w_snd_l == 0 && dut.w_snd_r == 0) au_tail++;
        else au_bad++;
    end

    task automatic cd();
        automatic int fd, n, bad = 0, t;
        automatic logic [31:0] w;
        automatic string s;
        if (!$value$plusargs("DISC=%s", s)) $fatal(1, "need +DISC");
        fd = $fopen(s, "rb"); n = $fread(disc, fd); $fclose(fd);
        wait (dut.r_go);
        while (wh(28'h10C) == 0) #10us;
        check("the SH-2's program", wh(28'h10C) == 1, $sformatf("STAT_M %h, step %0d, response %h %h, due %h",
              wh(28'h10C), wh(28'h110), wh(28'h114), wh(28'h118), wh(28'h11C)));
        for (int i = 0; i < 8192; i++) begin        // FAD 200-203, user data of mode 1
            w = wh(28'h1_0000 + 28'(i & ~3));
            if (w[8 * (3 - (i & 3)) +: 8] !== disc[512 + 2560 * (50 + i / 2048) + 16 + i % 2048]) bad++;
        end
        check("the sectors the DMA moved", bad == 0 && n > 200000, $sformatf("%0d bytes wrong", bad));
        bad = 0;
        for (int i = 0; i < 99; i++) begin          // Tracks: the image's table, control and FAD
            t = 32 + 4 * i;
            w = {disc[t+3], disc[t+2], disc[t+1], disc[t]} + 32'd150;
            if (i + 1 < int'(disc[9]) || i + 1 > int'(disc[10])) w = '1;
            if (wh(28'h1000 + 28'(4 * i)) !== w) bad++;
        end
        w = {disc[15], disc[14], disc[13], disc[12]} + 32'd150;
        check("the TOC", bad == 0 && (wh(28'h1194) & 32'hFF_FFFF) == w, $sformatf("%0d tracks wrong, lead-out %h", bad, wh(28'h1194)));
        t = int'(wh(28'h3_0000)) - 150; bad = 0;    // The file's two sectors, from its information
        for (int i = 0; i < 4096; i++) begin
            w = wh(28'h3_1000 + 28'(i & ~3));
            if (w[8 * (3 - (i & 3)) +: 8] !== disc[512 + 2560 * (t + i / 2048) + 16 + i % 2048]) bad++;
        end
        check("the file", bad == 0 && t > 20 && wh(28'h3_0004) == 2049 && wh(28'h3_0008) == 0,
              $sformatf("%0d bytes wrong, sector %0d, %0d bytes, %h", bad, t, wh(28'h3_0004), wh(28'h3_0008)));
        for (int i = 0; i < 400 && au_tail < 20; i++) #100us;
        check("the audio track", au_n == 6 * 588 && au_bad == 0 && au_tail >= 20,
              $sformatf("%0d samples, %0d wrong, %0d of silence after", au_n, au_bad, au_tail));
        $display("done at %0t", $time);
    endtask

    // The first transfer's time, as the image's own DDR3 path gives it
    task automatic listdma();
        automatic realtime t0;
        wait (dut.r_go);
        wait (dut.u_core.u_ss.u_scu.o_dma_busy); t0 = $realtime;
        wait (!dut.u_core.u_ss.u_scu.o_dma_busy);
        check("32 KB to VDP1 in less than 5 ms", $realtime - t0 < 5ms, $sformatf("%.0f us", ($realtime - t0) / 1us));
        while (wh(28'h10C) == 0) #10us;
        check("both transfers", wh(28'h10C) == 1, $sformatf("STAT_M %h, step %0d, at %h", wh(28'h10C), wh(28'h110), wh(28'h114)));
    endtask

    // The slave's H-blank and V-blank interrupts
    task automatic slblank();
        wait (dut.r_go);
        for (int i = 0; i < 12000 && wh(28'h10C) == 0; i++) #10us;
        check("224 H-blanks in each of two frames", wh(28'h10C) == 1, $sformatf("STAT_M %h, %0d and %0d", wh(28'h10C), wh(28'h110), wh(28'h114)));
    endtask

    task automatic cart();
        automatic logic [31:0] id [3] = '{32'h5C, 32'h5A, 32'hFF};
        for (int n = 0; n < 3; n++) begin
            if (n > 0) begin                    // The last start's results away, then bit 9's start
                force dut.w_remote = n == 1 ? 64'h9300 : 64'h300;
                wait (!dut.r_go);
                #2us;
                dut.u_mem.u_ddr3_mig.mem[24'(28'h220_010C >> 4)] = '0;
                force dut.w_remote = n == 1 ? 64'h9200 : 64'h200;
            end
            wait (dut.r_go);
            check("the area", dut.u_core.u_ss.u_smpc.i_area == (n == 0 ? 4'd1 : n == 1 ? 4'd2 : 4'd4));
            while (wh(28'h10C) == 0) #10us;
            check($sformatf("cartridge %0d", n), wh(28'h10C) == 1 && wh(28'h110) == id[n],
                  $sformatf("STAT_M %h, ID %h, at %h read %h, due %h", wh(28'h10C), wh(28'h110), wh(28'h114), wh(28'h118), wh(28'h11C)));
        end
    endtask

    string test = "dual";
    initial if ($test$plusargs("PROGRESS")) forever begin
        #500us $display("%0t: go %b, M %h, STAT_M %h, start %0d, blocks read %0d %0d written %0d, saves %0d pend %b busy %b", $time,
                      dut.r_go, dut.w_m_pc, wh(28'h10C), wh(28'h110), sd_reads, sv_reads, sv_writes, dut.w_sv_count, dut.w_sv_pend, dut.w_sv_busy);
        $fflush;
    end
    initial begin
        void'($value$plusargs("TEST=%s", test));
        writable = (test == "backup");
        #1us;
        check("D2 is out while the console waits", d2_n);
        if (test == "vdp2") vdp2(); else if (test == "backup") backup(); else if (test == "cd") cd(); else if (test == "cart") cart(); else if (test == "listdma") listdma(); else if (test == "slblank") slblank(); else dual();
        check("64 bit clocks and 1298 clocks an I2S frame", lck_n > 20 && bck_frame == 64 && lck_clks == 1298,
              $sformatf("%0d frames, %0d, %0d", lck_n, bck_frame, lck_clks));
        if (test == "vdp2") check("no disc behind this image", dut.w_cd_status[31:24] == 8'd7, $sformatf("%h", dut.w_cd_status));
        check("no error at the DDR3", !dut.w_cd_err && !dut.w_port_err && !dut.w_ddr_err && !dut.w_wr_err);
        check("D2 lit, D3 out", !d2_n && d3_n);
        $display("%s: ss_qk7_tb %s, %0d checks, %0d failed (%0d frames, %0d card setups)",
                 n_fail ? "FAIL" : "PASS", test, n_pass + n_fail, n_fail, frames, sd_setups);
        $finish;
    end
    initial begin
        #1200ms;
        $display("FAIL: ss_qk7_tb %s, no end: %0d frames, %0d blocks, go %b, word 110h %h, M %h S %h", test, frames, sd_reads,
                 dut.r_go, wh(28'h110), dut.w_m_pc, dut.w_s_pc);
        $finish;
    end
endmodule
`default_nettype wire
