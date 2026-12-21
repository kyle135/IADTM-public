// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_zedboard_tb.sv
//  Module:      nes_zedboard_tb
//  Description:
//      Smoke bench for nes_zedboard_top (Verilator, `make sim`): runs the whole top with
//      its behavioural 50 MHz clock (no MMCM) and the cartridge make converted, then
//      writes the VGA scanout of the last frame as a PPM, 640x480 at 4 bits a colour.
//      It also reports what reached the audio path: the sample's range after the volume (switches
//      all down: -18 dB) and the LRCLK frames sent. The codec is absent, so its I2C set-up ends in o_error.
//
//      Plusargs: +frames=N   scanout frames to run after the console leaves reset
//                            (default 4); the last is written
//                +ppm=path   output picture (default frame.ppm)
//                +SD=img     an SD card (zedboard_sd_card_model); the game on it must load
//                            (LD5) before the console starts
//                +sw=HH      the switches, hex (default 00): 40 is SW6, the scanlines
//                +btn=H      the buttons held, hex: {BTNU, BTND, BTNL, BTNR}
//                +hold_ns=N  BTNC held for N ns at the start (a later start)
//                +dump       write the CHR planes, PRG RAM, nametables and palette as hex
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_zedboard_tb;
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

    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ));

    nes_zedboard_top dut (
        .i_clk_100 ( 1'b0 ), .i_btn_c ( btn_c ), .i_btn ( btn ), .i_sw ( sw ), .o_led ( led ),
        .o_vga_r ( vga_r ), .o_vga_g ( vga_g ), .o_vga_b ( vga_b ),
        .o_vga_hs ( vga_hs ), .o_vga_vs ( vga_vs ),
        .o_ac_mclk ( ac_mclk ), .o_ac_bclk ( ac_bclk ), .o_ac_lrclk ( ac_lrclk ),
        .o_ac_sdata ( ac_sdata ), .o_ac_adr0 ( ac_adr0 ), .o_ac_adr1 ( ac_adr1 ),
        .io_ac_scl ( ac_scl ), .io_ac_sda ( ac_sda ),
        .io_usb1_dp ( ), .io_usb1_dn ( ), .io_usb2_dp ( ), .io_usb2_dn ( ),    // No controllers
        .o_sd_cs ( sd_cs ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ), .o_sd_sclk ( sd_sclk ));

    int          frames = 4;
    string       ppm;
    logic [11:0] pic [0:479][0:639];
    int          frame = 0, x = 0, y = 0, lr_frames = 0;
    logic        vs_q = 1'b1, hs_q = 1'b1, de_q = 1'b0, lr_q = 1'b0;
    logic signed [15:0] s_min = 16'sh7FFF, s_max = -16'sh8000;

    initial begin
        int hold_ns;
        void'($value$plusargs("frames=%d", frames));
        void'($value$plusargs("sw=%h", sw));
        void'($value$plusargs("btn=%h", btn));
        if ($value$plusargs("hold_ns=%d", hold_ns)) begin  // +hold_ns=N: BTNC held N ns at the start
            btn_c = 1'b1;
            #(hold_ns * 1ns);
            btn_c = 1'b0;
        end
    end

    // Scanout capture on the 25 MHz clock: DE marks the 640x480 picture
    always @(posedge dut.w_clk_pix) begin
        vs_q <= vga_vs; de_q <= dut.w_scan_de; lr_q <= ac_lrclk;
        if (vs_q && !vga_vs) begin
            if (dut.r_nes_rst_n) frame <= frame + 1;    // Counted from the console's start
            y <= 0;
            if (frame % 100 == 0) $display("[nes_zedboard_tb] scanout frame %0d  LEDs %08b", frame, led);
        end
        if (dut.w_scan_de) begin
            if (frame == frames && y < 480 && x < 640) pic[y][x] = {vga_r, vga_g, vga_b};
            x <= x + 1;
        end else if (de_q) begin
            x <= 0; y <= y + 1;
        end
        if (ac_lrclk && !lr_q) lr_frames <= lr_frames + 1;
        if (frame > 1) begin
            if (dut.w_audio < s_min) s_min <= dut.w_audio;
            if (dut.w_audio > s_max) s_max <= dut.w_audio;
        end
        if (frame == frames + 1) begin
            int fd;
            if (!$value$plusargs("ppm=%s", ppm)) ppm = "frame.ppm";
            fd = $fopen(ppm, "w");
            $fwrite(fd, "P3\n640 480\n15\n");
            for (int j = 0; j < 480; j++)
                for (int i = 0; i < 640; i++)
                    $fwrite(fd, "%0d %0d %0d\n", pic[j][i][11:8], pic[j][i][7:4], pic[j][i][3:0]);
            $fclose(fd);
            $display("[nes_zedboard_tb] wrote %s (scanout frame %0d); audio sample %0d..%0d, %0d LRCLK frames; LEDs %08b",
                     ppm, frames, s_min, s_max, lr_frames, led);
            if ($test$plusargs("dump")) begin
                $writememh("dump_chr_lo.hex", dut.u_nes.u_nes_vga_bg_test.r_chr_lo, 0, 16383);
                $writememh("dump_chr_hi.hex", dut.u_nes.u_nes_vga_bg_test.r_chr_hi, 0, 16383);
                $writememh("dump_prg.hex", dut.r_prg, 0, 32767);
                $writememh("dump_nt.hex", dut.u_nes.u_nes_vga_bg_test.r_nametable);
                $writememh("dump_pal.hex", dut.u_nes.u_nes_vga_bg_test.r_pal);
            end
            if ($test$plusargs("SD=")) begin
                if (!dut.w_sd_loaded) $fatal(1, "[nes_zedboard_tb] FAIL: the card's game did not load");
                $display("[nes_zedboard_tb] the card's game: mapper %0d, PRG mask %05h, CHR mask %05h, %0d blocks read",
                         dut.r_mapper, dut.r_prg_mask, dut.r_chr_mask, sd_reads);
            end
            $finish;
        end
    end
endmodule
`default_nettype wire
