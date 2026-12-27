// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The ZedBoard TurboDuo (hdl/tg16_duo_board.sv) against modelled hardware: the PS DDR
// (hvl/tg16_axi3_ddr_model.sv, random handshakes and latency) holding the HuCard image
// from sw/tg16_cart_image.py, and an SD card (hvl/tg16_sd_card_model.sv) holding a disc
// image from tg16_cd_image.py. Not in a regression (it needs the user's System Card and
// disc). Built and run by make duo_sys_check.
//   +DDR_LOAD=<bin>           the 1 MB HuCard image (sw/tg16_cart_image.py of the System Card)
//   +SD_IMAGE=<img>           the disc image (without it: no card, so no disc)
//   +TRACE_CD=<n>             print the first n SCSI commands (bytes, status) and sector reads
//   +TRACE_CDREG=<n>          print the first n CPU accesses to $1800-$1BFF ...
//   +TRACE_CDREG_AT=<f>       ... from vertical blank f on (default 0)
//   +FRAMES=<n>               vertical blanks to run (default 300)
//   +FRAME_OUT=<prefix>       write <prefix>_<frame>.ppm (512 x 480 RGB, the VGA picture) ...
//   +FRAME_AT=<a,b,...>       ... of the picture that follows each of these vertical blanks
//   +PAD=<f:v,f:v,...>        from vertical blank f on, the pad is v (hex, as tg16_rom_tb)
//   +PAD6                     the pad is a six-button one
//   +TRACE_VDC=<n>, +TRACE_CPU=<n>, +TRACE_AT=<f>, +DEBUG   as tg16_rom_tb
//   +WAV=<file>               record the sound, each sample the mean of 487 clocks
//                             (44,101 Hz), as the codec gets it in this build
// Every 60 frames: the frame, the cartridge's line fetches and DDR writes, SD reads, the
// ADPCM and CD audio activity. Fails on a DDR or SD error, an AXI fault, or a picture that
// stays one color.
module tg16_duo_sys_tb;
    parameter bit CD_ENA  = 1'b1;               // 0 with SGX_ENA: the SuperGrafx build
    parameter bit SGX_ENA = 1'b0;
    localparam logic [31:0] BASE = 32'h1000_0000;

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic [11:0] pad = 12'h000;
    logic        pad6 = 1'b0;
    wire        hs, vs, de, frame;
    wire  [7:0] r, g, b, gpio;
    wire  [1:0] cd_play_state;
    wire        sd_cs, sd_sclk, sd_mosi, sd_miso, disc, sd_busy, sd_err, ddr_err;
    wire  [2:0] sd_err_code;
    wire signed [15:0] audio_l, audio_r;

    wire [31:0] araddr, awaddr;
    wire [3:0]  arlen, awlen;
    wire        wlast;
    wire [63:0] rdata, wdata;
    wire [7:0]  wstrb;
    wire [1:0]  rresp, bresp;
    wire arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    wire ld_loaded, hucard;
    int  ddr_errors, ddr_reads, ddr_writes, sd_reads, sd_bad_adr;

    tg16_duo_board #(.BASE(BASE), .SD_HALF_SLOW(8), .CD_ENA(CD_ENA), .SGX_ENA(SGX_ENA)) u_board (
        .i_clk(clk), .i_rst_n(rst_n), .i_pad(pad[7:0]), .i_sgx(1'b1), .i_pad6(pad[11:8]), .i_pad6_ena(pad6),
        .o_vga_hs(hs), .o_vga_vs(vs), .o_vga_de(de), .o_vga_r(r), .o_vga_g(g), .o_vga_b(b),
        .o_audio_left(audio_l), .o_audio_right(audio_r), .o_frame(frame), .o_gpio(gpio),
        .o_sd_cs(sd_cs), .o_sd_sclk(sd_sclk), .o_sd_mosi(sd_mosi), .i_sd_miso(sd_miso),
        .o_disc(disc), .o_sd_busy(sd_busy), .o_sd_err(sd_err), .o_sd_err_code(sd_err_code),
        .o_ddr_err(ddr_err), .o_cd_play_state(cd_play_state),
        .i_sd_slow(1'b0), .o_sd_v2(), .o_sd_hc(), .o_hdr_asked(), .o_hdr_done(), .o_hdr_ok(),
        .o_sectors(), .o_lba(), .o_ld_busy(), .o_ld_loaded(ld_loaded), .o_hucard(hucard), .o_awlen(awlen), .o_wlast(wlast),
        .o_araddr(araddr), .o_arvalid(arvalid), .i_arready(arready), .o_arlen(arlen),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awvalid(awvalid), .i_awready(awready),
        .o_wdata(wdata), .o_wstrb(wstrb), .o_wvalid(wvalid), .i_wready(wready),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    tg16_axi3_ddr_model #(.MEM_BYTES(4 * 1024 * 1024), .BASE(BASE)) u_ddr (   // to the Arcade RAM's end
        .i_clk(clk), .i_dead(1'b0),
        .i_araddr(araddr), .i_arlen(arlen), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rresp(rresp), .o_rlast(rlast), .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awlen(awlen), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wstrb(wstrb), .i_wlast(wlast), .i_wvalid(wvalid), .o_wready(wready),
        .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready),
        .o_errors(ddr_errors), .o_reads(ddr_reads), .o_writes(ddr_writes));

    tg16_sd_card_model #(.ABSENT(1'b0)) u_card (
        .cs(sd_cs), .sclk(sd_sclk), .mosi(sd_mosi), .miso(sd_miso),
        .o_reads(sd_reads), .o_bad_adr(sd_bad_adr));

    // The console inside, for the traces
    wire cd_req   = u_board.w_img_req;
    wire cd_hdr   = u_board.w_img_hdr;
    wire [19:0] cd_lba = u_board.w_img_lba;

    // +TRACE_CD: each command (its bytes and status) and each sector read from the image
    int trace_cd = 0;
    initial void'($value$plusargs("TRACE_CD=%d", trace_cd));
    if (CD_ENA) begin : GEN_TRACE_CD
        logic st_q = 1'b0;
        wire  st = u_board.u_tg16.GEN_CD.u_cd.u_drive.r_ph == 3'd3;       // P_STATUS
        always @(posedge clk) begin
            st_q <= st;
            if (trace_cd > 0 && st && !st_q) begin
                trace_cd--;
                $display("  cd frame %0d: %02h %02h %02h %02h %02h %02h %02h %02h %02h %02h  status %02h",
                         nframe, u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[0], u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[1],
                         u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[2], u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[3],
                         u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[4], u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[5],
                         u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[6], u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[7],
                         u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[8], u_board.u_tg16.GEN_CD.u_cd.u_drive.r_cdb[9],
                         u_board.u_tg16.GEN_CD.u_cd.w_tdb);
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
    always @(posedge clk) if (CD_ENA && trace_cdreg > 0 && nframe >= trace_cdreg_at && u_board.u_tg16.w_cd_acc) begin
        trace_cdreg--;
        $display("  cdreg frame %0d: %s $%03h %02h  (pc %06h)", nframe, u_board.u_tg16.w_cd_wr ? "wr" : "rd",
                 u_board.u_tg16.w_cd_adr, u_board.u_tg16.w_cd_wr ? u_board.u_tg16.w_cd_wdat : u_board.u_tg16.w_cd_rdat, u_board.u_tg16.u_system.o_phy_adr);
    end

    // ADPCM activity, reported every 60 frames with CD_ENA
    longint adpcm_play_clks = 0, adpcm_loud_clks = 0, cd_play_clks = 0, cd_loud_clks = 0;
    if (CD_ENA) begin : GEN_ADPCM_COUNT
        always @(posedge clk) begin
            if (u_board.u_tg16.GEN_CD.u_cd.u_adpcm.r_playing) adpcm_play_clks++;
            if (u_board.u_tg16.o_cd_adpcm > 12'sd64 || u_board.u_tg16.o_cd_adpcm < -12'sd64) adpcm_loud_clks++;
            if (cd_play_state == 2'd0) cd_play_clks++;
            if (u_board.u_tg16.o_cd_left > 16'sd512 || u_board.u_tg16.o_cd_left < -16'sd512) cd_loud_clks++;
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
        if (u_board.u_tg16.u_vdc.i_cs) n_vdc++;
        if (u_board.u_tg16.w_video_acc && !u_board.u_tg16.w_video_vdc_sel) n_vce++;
    end
    always @(negedge u_board.u_tg16.w_irq1_n) n_irq++;
    int trace_n = 0;
    always @(posedge clk) if (trace_n > 0 && (u_board.u_tg16.u_vdc.i_cs || (u_board.u_tg16.w_video_acc && !u_board.u_tg16.w_video_vdc_sel))) begin
        trace_n--;
        $display("  %s %s %0d %02h  (phys %06h)", u_board.u_tg16.u_vdc.i_cs ? "VDC" : "VCE",
                 u_board.u_tg16.w_video_wr ? "wr" : "rd", u_board.u_tg16.w_video_adr,
                 u_board.u_tg16.w_video_wr ? u_board.u_tg16.w_video_wdat : (u_board.u_tg16.u_vdc.i_cs ? u_board.u_tg16.w_vdc_rdat : u_board.u_tg16.w_vce_rdat),
                 u_board.u_tg16.u_system.o_phy_adr);
    end
    initial void'($value$plusargs("TRACE_VDC=%d", trace_n));
    int trace_cpu = 0;
    int trace_at = 0, trace_cpu_n = 0;
    initial begin
        void'($value$plusargs("TRACE_CPU=%d", trace_cpu_n));
        if (!$value$plusargs("TRACE_AT=%d", trace_at)) trace_cpu = trace_cpu_n;
    end
    always @(posedge frame or negedge frame) if (trace_at != 0 && nframe + 1 == trace_at) trace_cpu = trace_cpu_n;
    always @(posedge clk) if (trace_cpu > 0 && u_board.u_tg16.u_system.w_cpu_ena && u_board.u_tg16.u_system.o_sync) begin
        trace_cpu--;
        $display("  fetch %06h: %02h", u_board.u_tg16.u_system.o_phy_adr, u_board.u_tg16.u_system.w_dat_bus);
    end

    // +TRACE_PAD=n +TRACE_PAD_AT=f: n accesses to the I/O port ($1000) from frame f
    int trace_pad = 0, trace_pad_at = 0;
    initial begin
        void'($value$plusargs("TRACE_PAD=%d", trace_pad));
        void'($value$plusargs("TRACE_PAD_AT=%d", trace_pad_at));
    end
    logic pad_cs_q = 1'b0;
    wire  pad_cs = u_board.u_tg16.u_system.u_cpu.w_gpio_cs;
    always @(posedge clk) begin
        pad_cs_q <= pad_cs;
        if (trace_pad > 0 && nframe >= trace_pad_at && pad_cs && !pad_cs_q) begin
            trace_pad--;
            $display("  pad frame %0d: %s %02h  (gpo %02h, pc %06h)", nframe,
                     u_board.u_tg16.u_system.u_cpu.w_cpu_write ? "wr" : "rd",
                     u_board.u_tg16.u_system.u_cpu.w_cpu_write ? u_board.u_tg16.u_system.u_cpu.w_cpu_wdata
                                                                : u_board.u_tg16.u_system.u_cpu.w_gpio_rdata,
                     u_board.u_tg16.u_system.o_gpio, u_board.u_tg16.u_system.o_phy_adr);
        end
    end

    // +TRACE_CRASH=n: the last n instruction fetches, printed when the CPU first fetches from
    // the I/O page (physical bank $FF), which no program runs from
    int trace_crash = 0, crash_w = 0;
    bit crashed = 0;
    logic [28:0] crash_ring [0:8191];               // {byte, physical address}
    initial void'($value$plusargs("TRACE_CRASH=%d", trace_crash));
    always @(posedge clk) if (trace_crash > 0 && !crashed && u_board.u_tg16.u_system.w_cpu_ena
                              && u_board.u_tg16.u_system.o_sync) begin
        crash_ring[crash_w[12:0]] <= {u_board.u_tg16.u_system.w_dat_bus, u_board.u_tg16.u_system.o_phy_adr};
        crash_w <= crash_w + 1;
        if (u_board.u_tg16.u_system.o_phy_adr[20:13] == 8'hFF) begin
            crashed = 1;
            show_cpu_state("at the crash");
            $display("  crash frame %0d: fetch from %06h; the %0d fetches before it:", nframe,
                     u_board.u_tg16.u_system.o_phy_adr, trace_crash);
            for (int i = crash_w - trace_crash; i < crash_w; i++)
                if (i >= 0) $display("  crash %06h: %02h", crash_ring[i[12:0]][20:0], crash_ring[i[12:0]][28:21]);
        end
    end

    // With +TRACE_CRASH: the CPU's MPRs and block-move registers, at the first write to the
    // CD window ($1800) from frame TRACE_CDREG_AT and again at the crash
    bit cpu_state_shown = 0;
    task automatic show_cpu_state(string why);
        $display("  cpu %s frame %0d: MPR %02h %02h %02h %02h %02h %02h %02h %02h  block move src %04h dst %04h len %04h",
                 why, nframe,
                 u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr0, u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr1,
                 u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr2, u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr3,
                 u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr4, u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr5,
                 u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr6, u_board.u_tg16.u_system.u_cpu.u_mmu.r_mpr7,
                 u_board.u_tg16.u_system.u_cpu.u_baseline_core.r_bmt_src,
                 u_board.u_tg16.u_system.u_cpu.u_baseline_core.r_bmt_dst,
                 u_board.u_tg16.u_system.u_cpu.u_baseline_core.r_bmt_length);
    endtask
    always @(posedge clk) if (CD_ENA && trace_crash > 0 && !cpu_state_shown && nframe >= trace_cdreg_at
                              && u_board.u_tg16.w_cd_acc && u_board.u_tg16.w_cd_wr
                              && u_board.u_tg16.w_cd_adr == '0) begin
        cpu_state_shown = 1;
        show_cpu_state("at the first $1800 write");
    end

    // Sound: the mean of each 487 clocks, as adau1761_out sends it in this build
    int wav_fd = 0, wav_n = 0, acc_n = 0;
    longint acc_l = 0, acc_r = 0;
    string wav_name = "";
    initial if ($value$plusargs("WAV=%s", wav_name)) begin
        wav_fd = $fopen(wav_name, "wb");
        repeat (44) $fwrite(wav_fd, "%c", 8'h00);           // Header, written at the end
    end
    always @(posedge clk) if (wav_fd != 0 && rst_n) begin
        acc_l += longint'(audio_l); acc_r += longint'(audio_r); acc_n++;
        if (acc_n == 487) begin
            automatic logic [15:0] l = 16'((acc_l * 68900 + (1 << 24)) >>> 25), r = 16'((acc_r * 68900 + (1 << 24)) >>> 25);
            $fwrite(wav_fd, "%c%c%c%c", l[7:0], l[15:8], r[7:0], r[15:8]);
            wav_n++; acc_n = 0; acc_l = 0; acc_r = 0;
        end
    end
    task automatic le32(input int fd, input int v);
        $fwrite(fd, "%c%c%c%c", v[7:0], v[15:8], v[23:16], v[31:24]);
    endtask
    task automatic finish_wav();
        int rate = 44101, bytes = wav_n * 4;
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
        string s, img;
        if (!$value$plusargs("SD_IMAGE=%s", img)) begin
            if (!$value$plusargs("DDR_LOAD=%s", s)) $fatal(1, "need +DDR_LOAD=<1 MB HuCard image>, or +SD_IMAGE of make sd_image");
        end
        if (img == "") $display("tg16_duo_sys_tb: no +SD_IMAGE: an empty card");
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
                $display("frame %0d  (ADPCM playing %0d clocks, loud %0d; CD audio playing %0d, loud %0d; %0d line fetches, %0d DDR writes, %0d SD blocks)",
                         nframe, adpcm_play_clks, adpcm_loud_clks, cd_play_clks, cd_loud_clks,
                         ddr_reads, ddr_writes, sd_reads);
            if (ddr_err || sd_err || ddr_errors != 0)
                $fatal(1, "tg16_duo_sys_tb: frame %0d: DDR error %0d, SD error %0d (code %0d), AXI faults %0d",
                       nframe, ddr_err, sd_err, sd_err_code, ddr_errors);
            end
            if (debug && nframe % 60 == 0)
                $display("  CR %04h MWR %04h HDR %04h VDW %04h BXR %0d BYR %0d DCR %04h SATB %04h RCR %0d | VCE %02h | VDC %0d VCE %0d accesses, %0d IRQ1 | adr %06h",
                         u_board.u_tg16.u_vdc.r_cr, u_board.u_tg16.u_vdc.r_mwr, u_board.u_tg16.u_vdc.r_hdr, u_board.u_tg16.u_vdc.r_vdw,
                         u_board.u_tg16.u_vdc.r_bxr, u_board.u_tg16.u_vdc.r_byr, u_board.u_tg16.u_vdc.r_dcr, u_board.u_tg16.u_vdc.r_dvssr,
                         u_board.u_tg16.u_vdc.r_rcr, u_board.u_tg16.u_vce.r_control, n_vdc, n_vce, n_irq,
                         u_board.u_tg16.u_system.o_phy_adr);
            if (out_prefix != "") foreach (at_list[i]) if (at_list[i] == nframe) begin
                grab_picture();
                write_ppm(nframe);
            end
        end
        if (out_prefix != "" && at_list.size() > 0 && !varied)
            $fatal(1, "tg16_duo_sys_tb: every saved picture is one color");
        finish_wav();
        if (ddr_err || sd_err || ddr_errors != 0 || sd_bad_adr != 0)
            $fatal(1, "tg16_duo_sys_tb: DDR error %0d, SD error %0d, AXI faults %0d", ddr_err, sd_err, ddr_errors);
        $display("tg16_duo_sys_tb: ran %0d frames (disc %0d, loaded from the card %0d, plain HuCard %0d): PASS", nframe, disc, ld_loaded, hucard);
        $finish;
    end
endmodule
`default_nettype wire
