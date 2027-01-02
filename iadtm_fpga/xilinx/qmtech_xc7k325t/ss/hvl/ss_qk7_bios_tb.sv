//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_bios_tb.sv
//  Module:      ss_qk7_bios_tb
//  Description:
//      The user's BIOS with a disc (Saturn Gate 10 step 7, doc/SS_GATE10.md; make bios_disc):
//      ss_qk7_top with its surroundings replaced by ss_qk7_fast_models.sv, since a start takes
//      many seconds of the console's time. The BIOS and the disc are read where they are.
//        +BIOS=<512 KB dump>  +DISC=<image from ss_disc_image.py>; without it, no disc
//        +FRAMES=<n>     run this long (900), or until the word at +DONE=<offset in WRAM-H, hex>
//                        is +DONEIS=<hex> (1), then +AFTER=<n> more frames (0)
//        +CLOCK=0        the SMPC's clock is not set, as on a console's first start
//        +SHOT=<n>       every n frames (30) the picture, if it has changed: shot_<frame>.ppm
//        +PRESS0=<frame>:<buttons> ... +PRESS15  pad 1 from then on (hex: Start Select R L X Y
//                        A B Right Left Down Up)
//        +AUDIO=<file>   the sound, 16-bit stereo, 44.1 kHz; +WRAMH=<file> WRAM-H at the end
//        +AREA=<n>  +CART=<n>  the area code (4, North America; 1 Japan) and the cartridge (0
//                        none, 1 or 2: 1 MB or 4 MB), as the card would give them
//        +KIND=<n>       what the disc check must have found (4, a Saturn disc); none: no check
//      The log has every command to the CD block that differs from the one before, its answer,
//      and every +SHOT frames where the SH-2s are, whether the screen is on (TVMD bit 15), how
//      many drawings VDP1 has ended and which interrupts are masked (IMS). Passes when the disc check's result is +KIND,
//      +DONE's word came, no sector was late and no access went beside the memory.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_bios_tb;
    logic clk = 1'b0;
    always #8.736 clk = ~clk;                   // 57.23 MHz
    wire  d1, d2, d3, d4;
    ss_qk7_top dut (
        .i_clk_50(clk), .i_sw2_n(1'b1), .i_sw3_n(1'b1), .o_led_d2_n(), .o_led_d3_n(), .o_led_d7_n(),
        .o_tmds_clk_p(), .o_tmds_clk_n(), .o_tmds_d_p(), .o_tmds_d_n(),
        .io_usb1_dp(d1), .io_usb1_dn(d2), .io_usb2_dp(d3), .io_usb2_dn(d4),
        .o_sd_cs(), .o_sd_mosi(), .i_sd_miso(1'b1), .o_sd_sclk(), .o_i2s_sck(), .o_i2s_bck(), .o_i2s_din(), .o_i2s_lck(),
        .ddr3_dq(), .ddr3_dqs_p(), .ddr3_dqs_n(), .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(), .ddr3_cas_n(), .ddr3_we_n(),
        .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(), .ddr3_dm(), .ddr3_odt());

    int n_fail = 0;
    task automatic check(string what, bit ok, string detail = "");
        $display("%s %s %s", ok ? "[ok]  " : "[FAIL]", what, detail);
        if (!ok) n_fail++;
    endtask
    function automatic logic [31:0] wh(input logic [19:0] ofs);         // Big-endian, in WRAM-H
        automatic logic [63:0] d = dut.u_mem.mem[21'h4_0000 + 21'(ofs >> 3)];
        automatic logic [31:0] w = ofs[2] ? d[63:32] : d[31:0];
        return {w[7:0], w[15:8], w[23:16], w[31:24]};
    endfunction

    // The picture, every second of the doubled lines
    logic [23:0] src [256][352];
    int  sx = 0, sy = 0, lines = 0, width = 0, frames = 0;
    bit  de_q = 0, vs_q = 1;
    always @(posedge clk) begin
        if (dut.w_scan_de && dut.r_dot == 2'd1) begin
            if (!sy[0] && sy < 512 && sx < 352) src[sy >> 1][sx] = dut.w_scan_rgb;
            sx++;
        end
        if (de_q && !dut.w_scan_de) begin width = sx; sx = 0; sy++; end
        if (vs_q && !dut.w_scan_vs) begin lines = sy; sy = 0; frames++; end
        de_q = dut.w_scan_de; vs_q = dut.w_scan_vs;
    end
    task automatic shot(input int n);
        automatic int fd = $fopen($sformatf("shot_%05d.ppm", n), "wb");
        $fwrite(fd, "P6\n%0d %0d\n255\n", width, lines / 2);
        for (int y = 0; y < lines / 2; y++) for (int x = 0; x < width; x++)
            $fwrite(fd, "%c%c%c", src[y][x][23:16], src[y][x][15:8], src[y][x][7:0]);
        $fclose(fd);
    endtask

    // The CD block's commands
    logic [3:0] r_area;
    logic [1:0] r_cart;
    int          cmds = 0, same = 0, refused = 0, late = 0, kind = -1, want_kind = -1;
    logic [63:0] cr_q = '1, ans_q = '1;
    logic        cmd_q, cmd_w = 0;
    always @(posedge clk) if (dut.r_go) begin
        if (dut.c_late) late++;
        cmd_q = dut.h_cmd && cmd_w;             // h_cmd stays up until the firmware takes it
        cmd_w = dut.h_cmd;
        if (dut.h_cmd && !cmd_q) begin
            cmds++;
            if (dut.h_cr != cr_q) begin
                if (same != 0) $display("             %0d more times", same);
                $display("frame %0d: CD %04x %04x %04x %04x, PC %h", frames, dut.h_cr[63:48], dut.h_cr[47:32], dut.h_cr[31:16], dut.h_cr[15:0], dut.w_m_pc);
                same = 0; ans_q = '1;
            end else same++;
            cr_q = dut.h_cr;
        end
        if (dut.h_set && dut.h_resp) begin
            if (dut.h_ans[63:56] == 8'hFF) refused++;
            if (cr_q[63:56] == 8'hE1 && cr_q[39:32] == 8'd0) kind = int'(dut.h_ans[39:32]);
            if (dut.h_ans != ans_q)
                $display("             -> %04x %04x %04x %04x, causes %04x", dut.h_ans[63:48], dut.h_ans[47:32], dut.h_ans[31:16], dut.h_ans[15:0], dut.h_hirq);
            ans_q = dut.h_ans;
        end
    end

    // VDP1's drawings that came to their end
    int   draws = 0;
    logic cef_q = 0;
    always @(posedge clk) begin
        cef_q <= dut.u_core.u_ss.u_vdp1.r_cef;
        if (dut.u_core.u_ss.u_vdp1.r_cef && !cef_q) draws++;
    end

    int afd = 0;
    always @(posedge clk) if (afd != 0 && dut.w_smp_ce)
        $fwrite(afd, "%c%c%c%c", dut.w_snd_l[7:0], dut.w_snd_l[15:8], dut.w_snd_r[7:0], dut.w_snd_r[15:8]);

    int unsigned press_at [16], n_press = 0;
    logic [11:0] press_btn [16];
    initial begin
        automatic int n_frames = 900, every = 30, set_clock = 1, after = 0, fd, c, n = 0, f;
        automatic logic [31:0] done_at = '0, done_is = 32'd1, crc_q = '1;
        automatic bit done = 0;
        automatic string s;
        void'($value$plusargs("FRAMES=%d", n_frames));
        void'($value$plusargs("SHOT=%d", every));
        void'($value$plusargs("CLOCK=%d", set_clock));
        void'($value$plusargs("DONE=%h", done_at));
        void'($value$plusargs("DONEIS=%h", done_is));
        void'($value$plusargs("AFTER=%d", after));
        void'($value$plusargs("KIND=%d", want_kind));
        if ($value$plusargs("AREA=%h", r_area)) force dut.r_area = r_area;
        if ($value$plusargs("CART=%d", r_cart)) force dut.r_cart = r_cart;
        for (int k = 0; k < 16; k++) if ($value$plusargs($sformatf("PRESS%0d=%%s", k), s)) begin
            if ($sscanf(s, "%d:%h", press_at[n_press], press_btn[n_press]) != 2) $fatal(1, "+PRESS%0d=%s", k, s);
            n_press++;
        end
        if ($value$plusargs("AUDIO=%s", s)) afd = $fopen(s, "wb");
        if (!$value$plusargs("BIOS=%s", s)) $fatal(1, "+BIOS=<file> is needed");
        #1;
        fd = $fopen(s, "rb");
        if (fd == 0) $fatal(1, "no %s", s);
        for (c = $fgetc(fd); c >= 0 && n < 524288; c = $fgetc(fd)) begin dut.u_mem.mem[n >> 3][8 * (n & 7) +: 8] = 8'(c); n++; end
        $fclose(fd);
        if (n != 524288) $fatal(1, "%s: %0d bytes", s, n);
        dut.u_mem.gpio = 64'h600;               // Start without the card's image; a pad in port 1
        wait (dut.r_go);
        if (set_clock != 0) begin repeat (4) @(posedge clk); dut.u_core.u_ss.u_smpc.r_ste = 1'b1; end
        while (frames < n_frames && !(done && after <= 0)) begin
            f = frames;
            wait (frames != f);
            for (int k = 0; k < int'(n_press); k++) if (frames == press_at[k]) begin
                $display("frame %0d: pad %03x", frames, press_btn[k]);
                dut.u_mem.gpio[27:16] = press_btn[k];
            end
            if (done) after--;
            else if (done_at != 0 && wh(20'(done_at)) == done_is) begin done = 1; $display("frame %0d: the word at %h is %h", frames, done_at, done_is); end
            if (frames % every == 0) begin
                $display("frame %0d: PC %h %h, CRC %h, %0d commands, drive %h, TVMD %h, %0d drawings, IMS %h", frames, dut.w_m_pc, dut.w_s_pc, dut.w_crc, cmds, dut.w_cd_status,
                         dut.u_core.u_ss.u_vdp2.r_tvmd, draws, dut.u_core.u_ss.u_scu.r_ims);
                if (dut.w_crc != crc_q) shot(frames);
                crc_q = dut.w_crc;
                $fflush;
            end
        end
        shot(frames);
        if (want_kind >= 0) check("the disc check's result", kind == want_kind, $sformatf("%0d, due %0d", kind, want_kind));
        if (done_at != 0) check("the word a program leaves", done, $sformatf("%h at %h", wh(20'(done_at)), done_at));
        check("no sector late", late == 0, $sformatf("%0d", late));
        check("the memory", dut.u_mem.n_bad == 0 && !dut.w_ddr_err && !dut.w_cd_err, $sformatf("%0d outside", dut.u_mem.n_bad));
        if ($value$plusargs("WRAMH=%s", s)) begin
            fd = $fopen(s, "wb");
            for (int a = 0; a < 1 << 20; a += 4) begin automatic logic [31:0] w = wh(20'(a)); $fwrite(fd, "%c%c%c%c", w[31:24], w[23:16], w[15:8], w[7:0]); end
            $fclose(fd);
        end
        if (afd != 0) $fclose(afd);
        $display("%s: ss_qk7_bios_tb, %0d frames, %0d CD commands, %0d refused", n_fail != 0 ? "FAIL" : "PASS", frames, cmds, refused);
        $finish;
    end
endmodule
`default_nettype wire
