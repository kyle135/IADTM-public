// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Runs a HuCard image on the whole console (tg16) and saves pictures; not in TOPS (it needs
// a ROM, and no commercial ROM is kept here).
//   -GCART_BYTES=<n>          the ROM size (393216 for a 384 KB card; a power of two otherwise)
//   -GCD_ENA=1                a TurboDuo: the image is the Super System Card (262144 bytes)
//   +CD_IMAGE=<img>           with CD_ENA, the disc in the drive (sw/tg16_cd_image.py)
//   +TRACE_CD=<n>             print the first n SCSI commands (bytes, status) and sector reads
//   +TRACE_CDREG=<n>          print the first n CPU accesses to $1800-$1BFF ...
//   +TRACE_CDREG_AT=<f>       ... from vertical blank f on (default 0)
//   +ROM=<hex>                the image, one $readmemh byte a word (sw/tg16_tools/tg16_rom_to_hex.py)
//   +FRAMES=<n>               vertical blanks to run (default 300)
//   +FRAME_OUT=<prefix>       write <prefix>_<frame>.ppm (512 x 480 RGB, the VGA picture) ...
//   +FRAME_AT=<a,b,...>       ... of the picture that follows each of these vertical blanks
//   +PAD=<f:v,f:v,...>        from vertical blank f on, the pad is v (hex; pressed = 1:
//                             Run Sel II I Left Down Right Up, e.g. 80 = Run; bits 11:8
//                             VI V IV III of a six-button pad)
//   +PAD6                     the pad is a six-button one
//   +TRACE_VDC=<n>            print the first n CPU accesses to the VDC and VCE
//   +TRACE_CPU=<n>            print the first n instruction fetches (physical address, opcode)
//   +TRACE_AT=<f>             start the +TRACE_CPU fetches at vertical blank f instead of reset
//   +DEBUG                    every 60 frames, the VDC registers, CPU accesses to the VDC
//                             and VCE, and the CPU address
//   +WAV=<file>               record the sound (with CD_ENA the mix of PSG, CD audio and
//                             ADPCM) to a 16-bit stereo WAV file, each sample the
//                             mean of 512 clocks (41.95 kHz), as the ZedBoard's codec gets it
// Prints the frame count every 60 frames, and fails if the picture stays one color.
module tg16_rom_tb #(parameter int CART_BYTES = 1048576, parameter bit CD_ENA = 1'b0);
    localparam int CART_A = (CART_BYTES == 393216) ? 19 : $clog2(CART_BYTES);

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic [11:0] pad = 12'h000;
    logic        pad6 = 1'b0;
    wire        hs, vs, de, frame;
    wire  [7:0] r, g, b, gpio;
    wire  [9:0] audio;
    wire        cd_present, cd_req, cd_hdr, cd_valid;
    wire [19:0] cd_lba;
    wire  [7:0] cd_data;
    wire  [1:0] cd_play_state;

    tg16_cd_disc_model u_disc (.i_clk(clk), .i_req(cd_req), .i_hdr(cd_hdr), .i_lba(cd_lba),
                               .o_present(cd_present), .o_valid(cd_valid), .o_data(cd_data));

    tg16 #(.CARTRIDGE_ENA(1'b1), .CART_BYTES(CART_BYTES), .CD_ENA(CD_ENA)) dut (
        .i_hucard(1'b0), .i_clk(clk), .i_rst_n(rst_n), .i_pad(pad[7:0]), .i_pad6(pad[11:8]), .i_pad6_ena(pad6), .i_sgx(1'b0),
        .i_cd_img_present(cd_present), .o_cd_img_req(cd_req), .o_cd_img_hdr(cd_hdr),
        .o_cd_img_lba(cd_lba), .i_cd_img_valid(cd_valid), .i_cd_img_data(cd_data),
        .o_cd_play_state(cd_play_state), .o_cd_play_lba(), .o_cd_adpcm(), .o_cd_left(), .o_cd_right(),
        .i_cart_we(1'b0), .i_cart_wadr('0), .i_cart_wdat(8'h00),
        .o_cart_cs(), .o_cart_wr(), .o_cart_adr(), .o_cart_wdat(), .i_cart_rdat(8'hFF),
        .i_cart_ready(1'b1), .o_cart_ena(), .o_cart_ac(),
        .o_vga_hsync(hs), .o_vga_vsync(vs), .o_vga_de(de), .o_vga_r(r), .o_vga_g(g), .o_vga_b(b),
        .o_audio(audio), .o_frame(frame), .o_gpio(gpio));

    // +TRACE_CD: each command (its bytes and status) and each sector read from the image
    int trace_cd = 0;
    initial void'($value$plusargs("TRACE_CD=%d", trace_cd));
    if (CD_ENA) begin : GEN_TRACE_CD
        logic st_q = 1'b0;
        wire  st = dut.GEN_CD.u_cd.u_drive.r_ph == 3'd3;       // P_STATUS
        always @(posedge clk) begin
            st_q <= st;
            if (trace_cd > 0 && st && !st_q) begin
                trace_cd--;
                $display("  cd frame %0d: %02h %02h %02h %02h %02h %02h %02h %02h %02h %02h  status %02h",
                         nframe, dut.GEN_CD.u_cd.u_drive.r_cdb[0], dut.GEN_CD.u_cd.u_drive.r_cdb[1],
                         dut.GEN_CD.u_cd.u_drive.r_cdb[2], dut.GEN_CD.u_cd.u_drive.r_cdb[3],
                         dut.GEN_CD.u_cd.u_drive.r_cdb[4], dut.GEN_CD.u_cd.u_drive.r_cdb[5],
                         dut.GEN_CD.u_cd.u_drive.r_cdb[6], dut.GEN_CD.u_cd.u_drive.r_cdb[7],
                         dut.GEN_CD.u_cd.u_drive.r_cdb[8], dut.GEN_CD.u_cd.u_drive.r_cdb[9],
                         dut.GEN_CD.u_cd.w_tdb);
            end
            if (trace_cd > 0 && cd_req) begin
                trace_cd--;
                $display("  cd frame %0d: image %s %0d", nframe, cd_hdr ? "header" : "sector", cd_lba);
            end
        end
    end

    int trace_cdreg = 0, trace_cdreg_at = 0;
    initial begin
        void'($value$plusargs("TRACE_CDREG=%d", trace_cdreg));
        void'($value$plusargs("TRACE_CDREG_AT=%d", trace_cdreg_at));
    end
    always @(posedge clk) if (CD_ENA && trace_cdreg > 0 && nframe >= trace_cdreg_at && dut.w_cd_acc) begin
        trace_cdreg--;
        $display("  cdreg frame %0d: %s $%03h %02h  (pc %06h)", nframe, dut.w_cd_wr ? "wr" : "rd",
                 dut.w_cd_adr, dut.w_cd_wr ? dut.w_cd_wdat : dut.w_cd_rdat, dut.u_system.o_phy_adr);
    end

    // ADPCM activity, reported every 60 frames with CD_ENA
    longint adpcm_play_clks = 0, adpcm_loud_clks = 0, cd_play_clks = 0, cd_loud_clks = 0;
    if (CD_ENA) begin : GEN_ADPCM_COUNT
        always @(posedge clk) begin
            if (dut.GEN_CD.u_cd.u_adpcm.r_playing) adpcm_play_clks++;
            if (dut.o_cd_adpcm > 12'sd64 || dut.o_cd_adpcm < -12'sd64) adpcm_loud_clks++;
            if (cd_play_state == 2'd0) cd_play_clks++;
            if (dut.o_cd_left > 16'sd512 || dut.o_cd_left < -16'sd512) cd_loud_clks++;
        end
    end

    int frames = 300, nframe = 0;
    int at_list [$];
    int pad_f [$], pad_v [$];
    string out_prefix = "";
    logic [23:0] pic [0:480*512-1];
    bit varied = 0, debug = 0;
    int n_vdc = 0, n_vce = 0, n_irq = 0;
    always @(posedge clk) begin
        if (dut.u_vdc.i_cs) n_vdc++;
        if (dut.w_video_acc && !dut.w_video_vdc_sel) n_vce++;
    end
    always @(negedge dut.w_irq1_n) n_irq++;
    int trace_n = 0;
    always @(posedge clk) if (trace_n > 0 && (dut.u_vdc.i_cs || (dut.w_video_acc && !dut.w_video_vdc_sel))) begin
        trace_n--;
        $display("  %s %s %0d %02h  (phys %06h)", dut.u_vdc.i_cs ? "VDC" : "VCE",
                 dut.w_video_wr ? "wr" : "rd", dut.w_video_adr,
                 dut.w_video_wr ? dut.w_video_wdat : (dut.u_vdc.i_cs ? dut.w_vdc_rdat : dut.w_vce_rdat),
                 dut.u_system.o_phy_adr);
    end
    initial void'($value$plusargs("TRACE_VDC=%d", trace_n));
    int trace_cpu = 0;
    int trace_at = 0, trace_cpu_n = 0;
    initial begin
        void'($value$plusargs("TRACE_CPU=%d", trace_cpu_n));
        if (!$value$plusargs("TRACE_AT=%d", trace_at)) trace_cpu = trace_cpu_n;
    end
    always @(posedge frame or negedge frame) if (trace_at != 0 && nframe + 1 == trace_at) trace_cpu = trace_cpu_n;
    always @(posedge clk) if (trace_cpu > 0 && dut.u_system.w_cpu_ena && dut.u_system.o_sync) begin
        trace_cpu--;
        $display("  fetch %06h: %02h", dut.u_system.o_phy_adr, dut.u_system.w_dat_bus);
    end

    // Sound: the mean of each 512 clocks, as adau1761_out sends it
    int wav_fd = 0, wav_n = 0, acc_n = 0;
    longint acc_l = 0, acc_r = 0;
    string wav_name = "";
    initial if ($value$plusargs("WAV=%s", wav_name)) begin
        wav_fd = $fopen(wav_name, "wb");
        repeat (44) $fwrite(wav_fd, "%c", 8'h00);           // Header, written at the end
    end
    always @(posedge clk) if (wav_fd != 0 && rst_n) begin
        acc_l += longint'(dut.o_audio_left); acc_r += longint'(dut.o_audio_right); acc_n++;
        if (acc_n == 512) begin
            automatic logic [15:0] l = 16'((acc_l + 256) >>> 9), r = 16'((acc_r + 256) >>> 9);
            $fwrite(wav_fd, "%c%c%c%c", l[7:0], l[15:8], r[7:0], r[15:8]);
            wav_n++; acc_n = 0; acc_l = 0; acc_r = 0;
        end
    end
    task automatic le32(input int fd, input int v);
        $fwrite(fd, "%c%c%c%c", v[7:0], v[15:8], v[23:16], v[31:24]);
    endtask
    task automatic finish_wav();
        int rate = 41948, bytes = wav_n * 4;
        if (wav_fd == 0) return;
        void'($fseek(wav_fd, 0, 0));
        $fwrite(wav_fd, "RIFF"); le32(wav_fd, 36 + bytes); $fwrite(wav_fd, "WAVEfmt ");
        le32(wav_fd, 16); $fwrite(wav_fd, "%c%c%c%c", 8'd1, 8'd0, 8'd2, 8'd0);
        le32(wav_fd, rate); le32(wav_fd, rate * 4); $fwrite(wav_fd, "%c%c%c%c", 8'd4, 8'd0, 8'd16, 8'd0);
        $fwrite(wav_fd, "data"); le32(wav_fd, bytes);
        $fclose(wav_fd);
        $display("wrote %s: %0d samples", wav_name, wav_n);
    endtask

    function automatic void parse_list(input string s, ref int q [$]);
        int v = 0; bit any = 0;
        for (int i = 0; i <= s.len(); i++) begin
            if (i == s.len() || s[i] == ",") begin if (any) q.push_back(v); v = 0; any = 0; end
            else if (s[i] >= "0" && s[i] <= "9") begin v = v * 10 + (s[i] - "0"); any = 1; end
        end
    endfunction

    function automatic void parse_pad(input string s);
        int f = 0, v = 0, part = 0;
        for (int i = 0; i <= s.len(); i++) begin
            byte c = (i < s.len()) ? s[i] : ",";
            if (c == ",") begin pad_f.push_back(f); pad_v.push_back(v); f = 0; v = 0; part = 0; end
            else if (c == ":") part = 1;
            else if (part == 0) f = f * 10 + (c - "0");
            else v = v * 16 + ((c >= "a") ? c - "a" + 10 : (c >= "A") ? c - "A" + 10 : c - "0");
        end
    endfunction

    task automatic grab_picture();
        int pl = -1, p = 0;
        logic prev = 0;
        @(negedge vs);
        forever begin
            @(posedge clk);
            if (de && !prev) begin pl++; p = 0; end
            if (de) begin pic[pl * 512 + p] = {r, g, b}; p++; end
            if (!de && prev && pl == 479) break;
            prev = de;
        end
    endtask

    task automatic write_ppm(input int f);
        string name = $sformatf("%s_%0d.ppm", out_prefix, f);
        int fd = $fopen(name, "wb");
        $fwrite(fd, "P6\n512 480\n255\n");
        for (int i = 0; i < 480 * 512; i++) $fwrite(fd, "%c%c%c", pic[i][23:16], pic[i][15:8], pic[i][7:0]);
        $fclose(fd);
        for (int i = 1; i < 480 * 512; i++) if (pic[i] != pic[0]) begin varied = 1; break; end
        $display("frame %0d: wrote %s", f, name);
    endtask

    initial begin
        string rom, s;
        if (!$value$plusargs("ROM=%s", rom)) $fatal(1, "need +ROM=<hex>");
        $readmemh(rom, dut.u_system.GEN_CART_ROM.u_cart_rom.mem);
        void'($value$plusargs("FRAMES=%d", frames));
        debug = $test$plusargs("DEBUG");
        void'($value$plusargs("FRAME_OUT=%s", out_prefix));
        if ($value$plusargs("FRAME_AT=%s", s)) parse_list(s, at_list);
        if ($value$plusargs("PAD=%s", s)) parse_pad(s);
        pad6 = $test$plusargs("PAD6");
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        while (nframe < frames) begin
            @(posedge frame or negedge frame);
            nframe++;
            foreach (pad_f[i]) if (pad_f[i] == nframe) begin
                pad = 12'(pad_v[i]); $display("frame %0d: pad %03h", nframe, pad);
            end
            if (nframe % 60 == 0) begin
                if (CD_ENA) $display("frame %0d  (ADPCM playing %0d clocks, loud %0d; CD audio playing %0d, loud %0d)",
                                     nframe, adpcm_play_clks, adpcm_loud_clks, cd_play_clks, cd_loud_clks);
                else        $display("frame %0d", nframe);
            end
            if (debug && nframe % 60 == 0)
                $display("  CR %04h MWR %04h HDR %04h VDW %04h BXR %0d BYR %0d DCR %04h SATB %04h RCR %0d | VCE %02h | VDC %0d VCE %0d accesses, %0d IRQ1 | adr %06h",
                         dut.u_vdc.r_cr, dut.u_vdc.r_mwr, dut.u_vdc.r_hdr, dut.u_vdc.r_vdw,
                         dut.u_vdc.r_bxr, dut.u_vdc.r_byr, dut.u_vdc.r_dcr, dut.u_vdc.r_dvssr,
                         dut.u_vdc.r_rcr, dut.u_vce.r_control, n_vdc, n_vce, n_irq,
                         dut.u_system.o_phy_adr);
            if (out_prefix != "") foreach (at_list[i]) if (at_list[i] == nframe) begin
                grab_picture();
                write_ppm(nframe);
            end
        end
        if (out_prefix != "" && at_list.size() > 0 && !varied)
            $fatal(1, "tg16_rom_tb: every saved picture is one color");
        finish_wav();
        $display("tg16_rom_tb: ran %0d frames: PASS", nframe);
        $finish;
    end
endmodule
`default_nettype wire
