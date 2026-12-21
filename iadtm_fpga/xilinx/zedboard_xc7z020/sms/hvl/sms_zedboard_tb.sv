//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author: Kyle D. Gilsdorf
//  File:        sms_zedboard_tb.sv
//  Module:      sms_zedboard_tb
//  Description:
//      Bench for sms_zedboard_top (Verilator, `make sim`): runs the whole top with its
//      behavioural 25 MHz clock (no MMCM) and the cartridge make converted, then writes
//      the VGA picture of the last frame as a PPM, 640x480 at 4 bits a colour. It also
//      reports what reached the audio path (the sample's range after the volume; switches
//      all down: -18 dB) and the LRCLK frames sent; the codec is absent, so its I2C
//      set-up ends in o_error. With +btn=N the D-pad buttons {U, D, L, R} are held from
//      frame 2.
//
//      Checks (fails with $fatal): the picture is not one colour; VSync and HSync have the
//      640x480 periods (800 and 420,000 clocks); LD7 (MMCM lock) is on; with +tone (the
//      default ROM plays one), the audio sample is not silent.
//
//      Plusargs: +frames=N   frames to run (default 4); the last is written
//                +ppm=path   output picture (default frame.ppm)
//                +btn=N      D-pad buttons held from frame 2 (default none)
//                +sw=HH      the switches (hex; 40 is the scanlines, then +btn=8 darkens them)
//                +tone       expect sound
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sms_zedboard_tb;
    logic [3:0]  btn = '0;
    logic [7:0]  sw  = '0;
    logic        btn_c = 1'b0;
    wire  [7:0]  led;
    wire  [3:0]  vga_r, vga_g, vga_b;
    wire         vga_hs, vga_vs;
    wire         ac_mclk, ac_bclk, ac_lrclk, ac_sdata, ac_adr0, ac_adr1;
    tri1         ac_scl, ac_sda;                // Board pull-ups
    wire         sd_cs, sd_sclk, sd_mosi, sd_miso;
    int          sd_reads, sd_bad;

    // An SD card (zedboard_sd_card_model, +SD=<img>; none without it)
    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ));

    sms_zedboard_top dut (
        .i_clk_100 ( 1'b0 ), .i_btn_c ( btn_c ), .i_btn ( btn ), .i_sw ( sw ), .o_led ( led ),
        .o_vga_r ( vga_r ), .o_vga_g ( vga_g ), .o_vga_b ( vga_b ),
        .o_vga_hs ( vga_hs ), .o_vga_vs ( vga_vs ),
        .o_ac_mclk ( ac_mclk ), .o_ac_bclk ( ac_bclk ), .o_ac_lrclk ( ac_lrclk ),
        .o_ac_sdata ( ac_sdata ), .o_ac_adr0 ( ac_adr0 ), .o_ac_adr1 ( ac_adr1 ),
        .io_ac_scl ( ac_scl ), .io_ac_sda ( ac_sda ),
        .io_usb1_dp ( ), .io_usb1_dn ( ), .io_usb2_dp ( ), .io_usb2_dn ( ),    // No controllers
        .o_sd_cs ( sd_cs ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ), .o_sd_sclk ( sd_sclk ));

    int          frames = 4, hold = 0;
    string       ppm;
    logic [11:0] pic [0:479][0:639];
    int          frame = 0, x = 0, y = 0, lr_frames = 0, cyc = 0;
    int          last_hs = -1, last_vs = -1, hs_per = 0, vs_per = 0;
    logic        vs_q = 1'b1, hs_q = 1'b1, lr_q = 1'b0;
    logic signed [15:0] s_min = 16'sh7FFF, s_max = -16'sh8000;

    initial begin
        void'($value$plusargs("frames=%d", frames));
        void'($value$plusargs("btn=%d", hold));
        void'($value$plusargs("sw=%h", sw));
    end

    // Picture capture on the 25 MHz clock. The registered syncs fall at pixel 656 of a
    // line and at the start of line 490 (the core's 640x480 timing; the pixel is registered
    // with them), so the pixel and line counts are taken from them.
    always @(posedge dut.w_clk) begin
        cyc <= cyc + 1;
        hs_q <= vga_hs; vs_q <= vga_vs; lr_q <= ac_lrclk;
        if (hs_q && !vga_hs) begin
            if (last_hs >= 0) hs_per <= cyc - last_hs;
            last_hs <= cyc;
            x <= 657;
        end else
            x <= (x == 799) ? 0 : x + 1;
        if (vs_q && !vga_vs) begin
            if (last_vs >= 0) vs_per <= cyc - last_vs;
            last_vs <= cyc;
            frame <= frame + 1;
            y <= 490;
            if (frame == 2) btn = 4'(hold);
        end else if (x == 799)
            y <= (y == 524) ? 0 : y + 1;
        if (frame == frames && y < 480 && x < 640) pic[y][x] = {vga_r, vga_g, vga_b};
        if (ac_lrclk && !lr_q) lr_frames <= lr_frames + 1;
        if (frame > 1) begin
            if (dut.w_audio < s_min) s_min <= dut.w_audio;
            if (dut.w_audio > s_max) s_max <= dut.w_audio;
        end
        if (frame == frames + 1) begin
            int fd, ncol;
            logic [11:0] first;
            if (!$value$plusargs("ppm=%s", ppm)) ppm = "frame.ppm";
            fd = $fopen(ppm, "w");
            $fwrite(fd, "P3\n640 480\n15\n");
            first = pic[0][0]; ncol = 1;
            for (int j = 0; j < 480; j++)
                for (int i = 0; i < 640; i++) begin
                    $fwrite(fd, "%0d %0d %0d\n", pic[j][i][11:8], pic[j][i][7:4], pic[j][i][3:0]);
                    if (pic[j][i] !== first) ncol = 2;
                end
            $fclose(fd);
            $display("[sms_zedboard_tb] wrote %s (frame %0d); HSync period %0d, VSync period %0d clocks; audio sample %0d..%0d, %0d LRCLK frames; LEDs %08b",
                     ppm, frames, hs_per, vs_per, s_min, s_max, lr_frames, led);
            if (ncol < 2)          $fatal(1, "[sms_zedboard_tb] the picture is one colour (%03h)", first);
            if (hs_per != 800)     $fatal(1, "[sms_zedboard_tb] HSync period %0d, expected 800", hs_per);
            if (vs_per != 420000)  $fatal(1, "[sms_zedboard_tb] VSync period %0d, expected 420000", vs_per);
            if (!led[7])           $fatal(1, "[sms_zedboard_tb] LD7 (lock) is off");
            if ($test$plusargs("tone") && (s_max - s_min < 16'sd256))
                                   $fatal(1, "[sms_zedboard_tb] no sound: sample %0d..%0d", s_min, s_max);
            if ($test$plusargs("SD=")) begin : SD_CHECK
                string rp; int fdr, k, bad; logic [7:0] b;
                if (!dut.w_sd_loaded) $fatal(1, "[sms_zedboard_tb] the card was not loaded");
                if ($value$plusargs("SDROM=%s", rp)) begin
                    fdr = $fopen(rp, "rb"); k = 0; bad = 0;
                    while ($fread(b, fdr) == 1) begin if (dut.r_rom[k] != b) bad++; k++; end
                    $fclose(fdr);
                    if (bad) $fatal(1, "[sms_zedboard_tb] %0d of %0d ROM bytes differ from the card's", bad, k);
                    $display("[sms_zedboard_tb] the card's %0d-byte ROM is in the block RAM (%0d blocks read), mask %05h",
                             k, sd_reads, dut.r_mask);
                end
            end
            $display("[sms_zedboard_tb] PASS");
            $finish;
        end
    end
endmodule
`default_nettype wire
