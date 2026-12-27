//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_qk7_tb.sv
//  Module:      tg16_qk7_tb
//  Description:
//      The whole TurboDuo image for the XC7K325T board, against the timed DDR3 controller
//      model and an SD card model (+SD_IMAGE): the card's HuCard is loaded into the DDR3
//      (+EXPECT, its first +BYTES bytes), the console starts from it and shows a picture. One
//      frame off the console is then compared, pixel by pixel, with the frame that goes to
//      the DVI encoders, through the interpolation worked out here. Then the I2S frame, the
//      LEDs and SW2. The board's MMCMs are not in it: the clocks are models.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module tg16_qk7_tb;
    logic clk_50 = 1'b0, sw2_n = 1'b1, sw3_n = 1'b1;
    always #10 clk_50 = ~clk_50;

    wire d2_n, d3_n, d7_n, cs, mosi, miso, sclk, bck, din, lck, sck, tcp, tcn;
    wire [2:0] tdp, tdn;
    wire dp1, dn1, dp2, dn2;
    assign (weak1, weak0) dp1 = 1'b0, dn1 = 1'b0, dp2 = 1'b0, dn2 = 1'b0;
    int  sd_reads, sd_bad, sd_setups, sd_cuts;

    tg16_qk7_top dut (
        .i_clk_50(clk_50), .i_sw2_n(sw2_n), .i_sw3_n(sw3_n),
        .o_led_d2_n(d2_n), .o_led_d3_n(d3_n), .o_led_d7_n(d7_n),
        .o_tmds_clk_p(tcp), .o_tmds_clk_n(tcn), .o_tmds_d_p(tdp), .o_tmds_d_n(tdn),
        .io_usb1_dp(dp1), .io_usb1_dn(dn1), .io_usb2_dp(dp2), .io_usb2_dn(dn2),
        .o_sd_cs(cs), .o_sd_mosi(mosi), .i_sd_miso(miso), .o_sd_sclk(sclk),
        .o_i2s_sck(sck), .o_i2s_bck(bck), .o_i2s_din(din), .o_i2s_lck(lck),
        .ddr3_dq(), .ddr3_dqs_p(), .ddr3_dqs_n(), .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(),
        .ddr3_cas_n(), .ddr3_we_n(), .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(),
        .ddr3_dm(), .ddr3_odt());
    tg16_sd_card_model u_card (.cs(cs), .sclk(sclk), .mosi(mosi), .miso(miso), .i_replug(1'b0),
        .o_reads(sd_reads), .o_bad_adr(sd_bad), .o_setups(sd_setups), .o_cuts(sd_cuts));

    int n_pass = 0, n_fail = 0;
    task automatic check(string what, bit ok, string detail = "");
        if (ok) n_pass++; else begin n_fail++; $display("[FAIL] %s %s", what, detail); end
    endtask

    // The console's frame, as it goes into the scaler
    logic [23:0] src [480][512];
    int  sx = 0, sy = 0, frames = 0;
    bit  hold = 0, de_q = 0, vs_q = 1;
    always @(posedge dut.w_clk) begin
        if (dut.w_scan_de && !hold && sy < 480 && sx < 512) src[sy][sx] = dut.w_scan_rgb;
        if (dut.w_scan_de) sx++;
        if (de_q && !dut.w_scan_de) begin sx = 0; sy++; end
        if (vs_q && !dut.w_scan_vs) begin
            if (sy == 480) frames++;
            sy = 0;
        end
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

    int lck_n = 0, bck_n = 0, bck_frame = 0;
    always @(posedge bck) bck_n++;
    always @(posedge lck) begin lck_n++; bck_frame = bck_n; bck_n = 0; end

    logic [7:0] want_mem [1048576];
    initial begin
        string s;
        int fd, bytes, bad, lit, r0;
        logic [23:0] colours [logic [23:0]];
        if (!$value$plusargs("EXPECT=%s", s) || !$value$plusargs("BYTES=%d", bytes)) $fatal(1, "need +EXPECT and +BYTES");
        fd = $fopen(s, "rb");
        if (fd == 0 || $fread(want_mem, fd) < bytes) $fatal(1, "+EXPECT: too short");
        $fclose(fd);
        #1us;
        check("D2 is out while the console waits", d2_n);
        wait (dut.w_ld_busy);
        wait (dut.u_board.w_con_rst_n);
        check("the card was loaded", dut.w_ld_loaded);
        check("no card error", !dut.w_sd_err && sd_bad == 0 && sd_cuts == 0);
        bad = 0;
        for (int i = 0; i < bytes; i++)
            if (dut.u_mem.u_ddr3_mig.mem[24'(i >> 4)][8 * (i & 15) +: 8] !== want_mem[i]) bad++;
        check("the HuCard in the DDR3", bad == 0, $sformatf("%0d bytes differ", bad));
        // Let it draw, then hold one frame of the console's and take the output's same one
        wait (frames == 6);
        r0 = resyncs;
        @(negedge dut.w_scan_vs);
        wait (sy == 479);
        @(negedge dut.w_scan_de) hold = 1;
        @(out_frame);
        bad = 0; lit = 0;
        for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) begin
            automatic int step = (512 * 6554) >> 6, pos = x * step, i = pos >> 16, f = (pos >> 8) & 255;
            automatic logic [23:0] a = src[y][i], b = (i == 511) ? a : src[y][i + 1], w;
            for (int c = 0; c < 3; c++)
                w[8*c +: 8] = 8'((int'(a[8*c +: 8]) * 256 + (int'(b[8*c +: 8]) - int'(a[8*c +: 8])) * f) >>> 8);
            if (out[y][x] !== w) begin
                if (bad < 4) $display("(%0d, %0d): %06x, not %06x", x, y, out[y][x], w);
                bad++;
            end
            if (w != 0) lit++;
            colours[w] = w;
        end
        check("the picture at the DVI encoders", bad == 0, $sformatf("%0d pixels differ", bad));
        check("the picture is not black", lit > 10000 && colours.size() > 3, $sformatf("%0d lit, %0d colours", lit, colours.size()));
        $display("%0d pixels lit, %0d colours", lit, colours.size());
        check("the output stays in step", resyncs == r0, $sformatf("%0d times put right", resyncs - r0));
        if ($value$plusargs("PPM=%s", s)) begin
            fd = $fopen(s, "wb"); $fwrite(fd, "P6\n640 480\n255\n");
            for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) $fwrite(fd, "%c%c%c", out[y][x][23:16], out[y][x][15:8], out[y][x][7:0]);
            $fclose(fd);
        end
        check("64 bit clocks an I2S frame", lck_n > 100 && bck_frame == 64, $sformatf("%0d frames, %0d", lck_n, bck_frame));
        check("the DDR3's port has no error", !dut.w_port_err && !dut.w_ddr_err);
        check("D2 lit, D3 out", !d2_n && d3_n);
        sw2_n = 1'b0; #5us;
        check("SW2 stops the console", !dut.u_board.w_con_rst_n && d2_n);
        sw2_n = 1'b1;
        wait (dut.w_ld_busy);
        check("and the card is read again", 1);
        $display("%s: tg16_qk7_tb, %0d checks, %0d failed", n_fail ? "FAIL" : "PASS", n_pass + n_fail, n_fail);
        $finish;
    end
    initial begin #1500ms; $display("FAIL: tg16_qk7_tb, no end (%0d frames, %0d blocks)", frames, sd_reads); $finish; end
endmodule
`default_nettype wire
