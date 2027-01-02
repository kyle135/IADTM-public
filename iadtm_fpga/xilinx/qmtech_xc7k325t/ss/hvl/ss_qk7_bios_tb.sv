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
//        +PRESS0=<frame>:<buttons> ... +PRESS63  pad 1 from then on (hex: Start Select R L X Y
//                        A B Right Left Down Up)
//        +BKIN=<file>    backup RAM at the start, 32 KB as on the card (else blank); +BKOUT=<file>
//                        at each line of the log once it was written
//        +SND=1          the sound CPU's work, each key-on, the SH-2s' writes to its mailbox
//        +CDT=1          how the master SH-2 reads each transfer from the CD block
//        +AUDIO=<file>   the sound, 16-bit stereo, 44.1 kHz; +WRAMH=<file> WRAM-H at the end
//        +AREA=<n>  +CART=<n>  the area code (4, North America; 1 Japan) and the cartridge (0
//                        none, 1 or 2: 1 MB or 4 MB), as the card would give them
//        +STATE=<n>     at frame n, and every +EVERY=<n> frames after it, what the video chips
//                        hold: vdp2_<frame>.bin and vdp1_<frame>.bin for vdp2_ref.py and
//                        vdp1_ref.py, fb_<frame>.bin VDP1's two framebuffers as they lie, and
//                        WRAM-H: wram_<frame>.bin
//        +PROF=<n>       from frame n on, with each line of the log: the master SH-2's accesses by
//                        area, its divisions and the SCU DSP's starts
//        +JUMPS=<n>      from frame n to +JUMPSTO=<n>, in jumps.txt: each jump the master SH-2 makes,
//                        as frame, from, to, and PR, R0, R4, R5, R6, R7 as they are then
//        +KIND=<n>       what the disc check must have found (4, a Saturn disc); none: no check
//      The log has every command to the CD block that differs from the one before, its answer,
//      and every +SHOT frames where the SH-2s are, whether the screen is on (TVMD bit 15), how
//      many drawings VDP1 has ended and which interrupts are masked (IMS); then the CD's
//      sound as it reaches the SCSP, how the program mixes it, and what comes out. Passes when
//      the disc check's result is +KIND, +DONE's word came, no sector was late and no access
//      went beside the memory.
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
    logic [23:0] src [256][704];
    int  sx = 0, sy = 0, lines = 0, width = 0, frames = 0;
    bit  de_q = 0, vs_q = 1;
    always @(posedge clk) begin
        if (dut.w_scan_de && dut.w_dot_ce) begin
            if (!sy[0] && sy < 512 && sx < 704) src[sy >> 1][sx] = dut.w_scan_rgb;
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

    // +JUMPS=<frame> +JUMPSTO=<frame>: where the program of the master SH-2 goes
    int          jmp_at = -1, jmp_to = 0, jfd = 0;
    logic [31:0] jmp_q = 0;
    initial begin
        void'($value$plusargs("JUMPS=%d", jmp_at)); void'($value$plusargs("JUMPSTO=%d", jmp_to));
        if (jmp_at >= 0) jfd = $fopen("jumps.txt", "w");
    end
    always @(posedge clk) if (jfd != 0 && dut.u_core.u_ss.u_sh2_master.o_retire) begin
        if (frames >= jmp_at && frames <= jmp_to && dut.w_m_pc != jmp_q + 32'd2)
            $fdisplay(jfd, "%0d %h %h %h %h %h %h %h %h", frames, jmp_q, dut.w_m_pc, dut.u_core.u_ss.u_sh2_master.u_core.r_pr,
                      dut.u_core.u_ss.u_sh2_master.u_core.r_gpr[0], dut.u_core.u_ss.u_sh2_master.u_core.r_gpr[4], dut.u_core.u_ss.u_sh2_master.u_core.r_gpr[5],
                      dut.u_core.u_ss.u_sh2_master.u_core.r_gpr[6], dut.u_core.u_ss.u_sh2_master.u_core.r_gpr[7]);
        jmp_q <= dut.w_m_pc;
    end
    // +PROF=<frame>: from there on, with each line of the log, the master's external accesses by
    // area, its divisions and the SCU DSP's starts; for 4 frames the first divisions, the DSP's
    // starts and the writes to the head of VDP1's command table in full
    logic v1_q = 0;
    `define MST dut.u_core.u_ss.u_sh2_master
    int   prof = -1;
    int   ar [256], aw [256], divs = 0, dsps = 0, shown = 0;
    logic [5:0]  dc_q = 0;
    logic [63:0] dvd_q;
    logic        ex_q = 0, db_q = 0;
    int          n_dd = 0, n_dw = 0;
    initial begin void'($value$plusargs("PROF=%d", prof)); foreach (ar[i]) begin ar[i] = 0; aw[i] = 0; end end
    always @(posedge clk) if (prof >= 0 && frames >= prof) begin
        if (`MST.i_ce && `MST.e_req && `MST.bus_rdy) begin
            if (`MST.e_we) aw[`MST.e_adr[26:19]]++; else ar[`MST.e_adr[26:19]]++;
        end
        dc_q <= `MST.u_divu.r_cnt;
        if (`MST.u_divu.r_cnt == 0) dvd_q <= {`MST.u_divu.r_dvdnth, `MST.u_divu.r_dvdntl};
        if (dc_q != 0 && `MST.u_divu.r_cnt == 0) begin
            divs++;
            if (frames < prof + 4 && shown < 400) begin
                shown++;
                $display("frame %0d: %h / %h = %h rest %h", frames, dvd_q, `MST.u_divu.r_dvsr, `MST.u_divu.r_dvdntl, `MST.u_divu.r_dvdnth);
            end
        end
        ex_q <= dut.u_core.u_ss.u_scu.u_dsp.r_ex;
        if (dut.u_core.u_ss.u_scu.u_dsp.r_ex && !ex_q) begin
            dsps++;
            if (frames < prof + 4) $display("frame %0d: SCU DSP starts at %h", frames, dut.u_core.u_ss.u_scu.u_dsp.r_pc);
        end
        if (!dut.u_core.u_ss.u_scu.u_dsp.r_ex && ex_q && frames < prof + 4)
            $display("frame %0d: SCU DSP stops at %h, E %b", frames, dut.u_core.u_ss.u_scu.u_dsp.r_pc, dut.u_core.u_ss.u_scu.u_dsp.r_e);
        db_q <= dut.u_core.u_ss.u_scu.u_dsp.r_dbusy;
        if (dut.u_core.u_ss.u_scu.u_dsp.r_dbusy && !db_q) begin
            n_dd++;
            if (frames < prof + 4 && n_dd < 300)
                $display("frame %0d: SCU DSP %s, RAM %0d, %0d words, RA0 %h WA0 %h", frames, dut.u_core.u_ss.u_scu.u_dsp.r_dwr ? "writes" : "reads",
                         dut.u_core.u_ss.u_scu.u_dsp.r_dram, dut.u_core.u_ss.u_scu.u_dsp.r_dcnt, {dut.u_core.u_ss.u_scu.u_dsp.r_ra0[24:0], 2'b00}, {dut.u_core.u_ss.u_scu.u_dsp.r_wa0[24:0], 2'b00});
        end
        if (dut.u_core.u_ss.u_scu.u_dsp.o_dma_req && dut.u_core.u_ss.u_scu.u_dsp.i_dma_ready && dut.u_core.u_ss.u_scu.u_dsp.i_ce && frames < prof + 4) begin
            n_dw++;
            if (n_dw < 1500) $display("frame %0d:   %s %h %h", frames, dut.u_core.u_ss.u_scu.u_dsp.o_dma_we ? "w" : "r", dut.u_core.u_ss.u_scu.u_dsp.o_dma_adr,
                                     dut.u_core.u_ss.u_scu.u_dsp.o_dma_we ? dut.u_core.u_ss.u_scu.u_dsp.o_dma_wdat : dut.u_core.u_ss.u_scu.u_dsp.i_dma_rdat);
        end
        if (`MST.i_ce && `MST.e_req && `MST.bus_rdy && frames < prof + 4 && (`MST.e_adr[26:8] == 19'h5FE00 || `MST.e_adr[26:8] == 19'h5D000))
            $display("frame %0d: SH-2 %s %h %h %h", frames, `MST.e_we ? "writes" : "reads", `MST.e_adr, `MST.e_wdat, `MST.e_be);
        if (frames < prof + 4 && dut.u_core.u_ss.u_vdp1.i_b_req && !v1_q && dut.u_core.u_ss.u_vdp1.i_b_we
            && dut.u_core.u_ss.u_vdp1.i_b_sel == 2'd0 && dut.u_core.u_ss.u_vdp1.i_b_ofs < 19'h200)
            $display("frame %0d: VDP1 table %h: %h %h", frames, {dut.u_core.u_ss.u_vdp1.i_b_ofs[18:2], 2'b00}, dut.u_core.u_ss.u_vdp1.i_b_wdat, dut.u_core.u_ss.u_vdp1.i_b_be);
    end
    task automatic prof_line();
        $write("             %0d divisions, %0d DSP starts; reads, writes:", divs, dsps);
        foreach (ar[i]) if (ar[i] + aw[i] != 0) begin $write(" %07x %0d,%0d", i << 19, ar[i], aw[i]); ar[i] = 0; aw[i] = 0; end
        $write("\n"); divs = 0; dsps = 0;
    endtask

    // The SCU's DMA, every transfer
    `define SCU dut.u_core.u_ss.u_scu
    logic [1:0] es_q = 0;
    int         n_dma = 0;
    always @(posedge clk) begin
        es_q <= `SCU.e_st;
        if (`SCU.e_st != es_q && n_dma < 4000) begin
            n_dma++;
            if (`SCU.e_st == 2'd1) $display("frame %0d: DMA %0d from %h to %h, %h bytes at %0t", frames, `SCU.e_lvl, `SCU.e_src, `SCU.e_dst, `SCU.e_cnt, $time);
            if (`SCU.e_st == 2'd2) $display("frame %0d: DMA %0d ends at %0t", frames, `SCU.e_lvl, $time);
            if (`SCU.e_st == 2'd3) $display("frame %0d: DMA %0d table %h", frames, `SCU.e_lvl, `SCU.e_tbl);
        end
        if (`SCU.r_ill_ev) $display("frame %0d: DMA illegal", frames);
        if (`SCU.w_go != 0 && `SCU.i_ce) $display("frame %0d: DMA go %b, %h to %h, state %0d", frames, `SCU.w_go, `SCU.r_dr[0], `SCU.r_dw[0], `SCU.e_st);
        if (`SCU.w_stop) $display("frame %0d: DMA stopped by DSTP", frames);
    end
    task automatic dma_line();
        $display("             DMA state %0d, waiting %b, cycle %b %h we %b, %h to go; DSP's cycle %b %h we %b, owner %b", `SCU.e_st, `SCU.r_trig, `SCU.e_req, `SCU.e_adr, `SCU.e_we, `SCU.e_cnt,
                 `SCU.d_req, `SCU.d_adr, `SCU.d_we, `SCU.r_own);
    endtask

    // VDP1's drawings that came to their end
    int   draws = 0;
    logic cef_q = 0;
    always @(posedge clk) begin
        cef_q <= dut.u_core.u_ss.u_vdp1.r_cef;
        if (dut.u_core.u_ss.u_vdp1.r_cef && !cef_q) draws++;
    end

    // The video chips' registers, VRAM and colour RAM, kept from the writes on the B-bus
    logic [7:0] v2 [512 + 4096 + 524288], v1 [32];
    logic       v2_q = 0;
    initial begin foreach (v2[i]) v2[i] = '0; foreach (v1[i]) v1[i] = '0; end
    always @(posedge clk) begin
        v2_q <= dut.u_core.u_ss.u_vdp2.i_b_req && !dut.u_core.u_ss.u_vdp2.o_b_ready;
        v1_q <= dut.u_core.u_ss.u_vdp1.i_b_req && !dut.u_core.u_ss.u_vdp1.o_b_ready;
        for (int k = 0; k < 4; k++) begin
            if (dut.u_core.u_ss.u_vdp2.i_b_req && !v2_q && dut.u_core.u_ss.u_vdp2.i_b_we && dut.u_core.u_ss.u_vdp2.i_b_be[3 - k])
                v2[v2_at(dut.u_core.u_ss.u_vdp2.i_b_sel, {dut.u_core.u_ss.u_vdp2.i_b_ofs[18:2], 2'(k)})]
                    = dut.u_core.u_ss.u_vdp2.i_b_wdat[31 - 8 * k -: 8];
            if (dut.u_core.u_ss.u_vdp1.i_b_req && !v1_q && dut.u_core.u_ss.u_vdp1.i_b_we && dut.u_core.u_ss.u_vdp1.i_b_be[3 - k]
                && dut.u_core.u_ss.u_vdp1.i_b_sel == 2'd2)
                v1[{dut.u_core.u_ss.u_vdp1.i_b_ofs[4:2], 2'(k)}] = dut.u_core.u_ss.u_vdp1.i_b_wdat[31 - 8 * k -: 8];
        end
    end
    function automatic int v2_at(input logic [1:0] sel, input logic [18:0] a);
        case (sel)
            2'd0:    return 4608 + int'(a);
            2'd1:    return 512 + int'(a[11:0]);
            default: return int'(a[8:0]);
        endcase
    endfunction
    task automatic save_state(input int f);
        automatic int fd = $fopen($sformatf("vdp2_%05d.bin", f), "wb");
        foreach (v2[i]) $fwrite(fd, "%c", v2[i]);
        $fclose(fd);
        fd = $fopen($sformatf("vdp1_%05d.bin", f), "wb");       // no clipping: a list sets its own
        for (int i = 0; i < 48; i++) $fwrite(fd, "%c", i < 32 ? v1[i] : 8'h00);
        for (int i = 32'h50_0000; i < 32'h58_0000; i++) $fwrite(fd, "%c", dut.u_mem.mem[i >> 3][8 * (i & 7) +: 8]);
        for (int i = 0; i < 262144; i++) $fwrite(fd, "%c", 8'h00);
        $fclose(fd);
        fd = $fopen($sformatf("fb_%05d.bin", f), "wb");
        for (int i = 0; i < 524288; i++) $fwrite(fd, "%c", dut.u_core.u_ss.u_vdp1.u_fbram.r_mem[i >> 3][8 * (i & 7) +: 8]);
        $fclose(fd);
        fd = $fopen($sformatf("wram_%05d.bin", f), "wb");       // WRAM-H
        for (int a = 0; a < 1 << 20; a += 4) begin automatic logic [31:0] w = wh(20'(a)); $fwrite(fd, "%c%c%c%c", w[31:24], w[23:16], w[15:8], w[7:0]); end
        $fclose(fd);
        fd = $fopen($sformatf("scsp_%05d.bin", f), "wb");       // The SCSP's registers as written
        foreach (sc_reg[i]) $fwrite(fd, "%c%c%c%c", sc_reg[i][31:24], sc_reg[i][23:16], sc_reg[i][15:8], sc_reg[i][7:0]);
        $fclose(fd);
        $display("frame %0d: state saved", f);
    endtask

    // The CD's sound at the SCSP: its peak since the last line, and how the program mixes it:
    // slots 16 and 17's EFSDL and EFPAN, the master volume
    int         cd_peak = 0, out_peak = 0;
    logic [31:0] sc_reg [1024];                 // The SCSP's registers as they were written
    int         mpro_n = 0;                     // Writes that put a DSP step that is not 0
    initial for (int i = 0; i < 1024; i++) sc_reg[i] = '0;
    always @(posedge clk) begin
        if (dut.w_cdda_ce && int'($signed(dut.w_cdda_l)) > cd_peak) cd_peak = int'($signed(dut.w_cdda_l));
        if (dut.w_smp_ce && int'($signed(dut.w_snd_l)) > out_peak) out_peak = int'($signed(dut.w_snd_l));
        if (dut.u_core.u_ss.u_scsp.w_rf_take && dut.u_core.u_ss.u_scsp.w_rf_we) begin : SHADOW
            automatic logic [9:0]  a = dut.u_core.u_ss.u_scsp.w_rf_idx;
            automatic logic [31:0] q = sc_reg[a];
            for (int b = 0; b < 4; b++) if (dut.u_core.u_ss.u_scsp.w_rf_be[b]) sc_reg[a][8 * b +: 8] = dut.u_core.u_ss.u_scsp.w_rf_wdat[8 * b +: 8];
            if (a[9:8] == 2'd2 && sc_reg[a] != 0) mpro_n++;
            if ((a == 10'h085 || a == 10'h08D) && sc_reg[a] != q)
                $display("frame %0d: SCSP slot %0d EFSDL/EFPAN %h", frames, a == 10'h085 ? 16 : 17, sc_reg[a][7:0]);
        end
    end

    // +SND=1: the sound CPU and the keys. A write with KYONEX prints the slots whose KYONB is
    // set; the SH-2s' writes to the first 4 KB of sound RAM (a driver's mailbox) print too
    `define SCS dut.u_core.u_ss.u_scsp
    int          snd = 0, sc_cyc = 0, sc_iack = 0, sc_regw = 0, n_mail = 0, n_key = 0;
    logic [23:0] sc_pc = '0;
    logic        sc_as_q = 1, sb_q = 0;
    initial void'($value$plusargs("SND=%d", snd));
    always @(posedge clk) if (snd != 0) begin
        sc_as_q <= `SCS.w_as_n;
        sb_q    <= `SCS.i_b_req && !`SCS.o_b_ready;
        if (sc_as_q && !`SCS.w_as_n) begin
            sc_cyc++;
            if (`SCS.w_fc == 3'b110) sc_pc = {`SCS.w_adr, 1'b0};
            if (`SCS.w_fc == 3'b111) sc_iack++;
            if (!`SCS.w_rd_wr_n && `SCS.w_adr[20]) sc_regw++;
        end
        if (`SCS.i_b_req && !sb_q && `SCS.i_b_we && !`SCS.i_b_sel && `SCS.i_b_ofs < 19'h1000 && !dut.u_core.u_ss.u_scu.o_dma_busy && n_mail < 2000) begin
            n_mail++;
            $display("frame %0d: sound RAM %h <- %h, be %b", frames, `SCS.i_b_ofs, `SCS.i_b_wdat, `SCS.i_b_be);
        end
        if (`SCS.w_rf_take && `SCS.w_rf_we && `SCS.w_rf_idx[9:8] == 2'd0 && `SCS.w_rf_idx[2:0] == 3'd0 && `SCS.w_rf_be[3] && `SCS.w_rf_wdat[28] && n_key < 2000) begin
            n_key++;
            for (int i = 0; i < 32; i++) begin
                automatic logic [31:0] w0 = i == int'(`SCS.w_rf_idx[7:3]) ? {`SCS.w_rf_wdat[31:16], `SCS.w_rf_be[1:0] == 2'b11 ? `SCS.w_rf_wdat[15:0] : sc_reg[8 * i][15:0]} : sc_reg[8 * i];
                if (w0[27]) $display("frame %0d: key on, slot %0d: %h %h %h %h %h %h", frames, i, w0, sc_reg[8 * i + 1], sc_reg[8 * i + 2], sc_reg[8 * i + 3], sc_reg[8 * i + 4], sc_reg[8 * i + 5]);
            end
        end
    end
    task automatic snd_line();
        $display("             sound CPU: on %b, code at %h, %0d cycles, %0d acknowledges, %0d register writes, level %0d", `SCS.i_snd_on, sc_pc, sc_cyc, sc_iack, sc_regw, `SCS.w_ipl);
        sc_cyc = 0; sc_iack = 0; sc_regw = 0;
    endtask

    // +CDT=1: how the master SH-2 takes a transfer from the CD block: each transfer's first
    // and last reads of the data port, and the first writes after them
    int          cdt = 0, n_dr = 0, n_pw = 0;
    logic [63:0] dr_last = '0;
    initial void'($value$plusargs("CDT=%d", cdt));
    always @(posedge clk) if (cdt != 0) begin
        if (dut.h_cmd && !cmd_w) begin
            if (n_dr != 0) $display("frame %0d: %0d reads of the data port, the last %h", frames, n_dr, dr_last);
            n_dr = 0; n_pw = 0;
        end
        if (dut.u_core.u_ss.i_ce_sys && dut.u_core.u_ss.w_m_req[1] && dut.u_core.u_ss.w_m_ready[1]) begin
            if (dut.u_core.u_ss.w_m_adr[1][26:16] == 11'h581 || dut.u_core.u_ss.w_m_adr[1][26:15] == 12'hB13) begin
                n_dr++; dr_last = {5'd0, dut.u_core.u_ss.w_m_adr[1][26:0], dut.u_core.u_ss.w_m_rdat};
                if (n_dr <= 12) $display("frame %0d: port %h, we %b, be %b: %h", frames, dut.u_core.u_ss.w_m_adr[1], dut.u_core.u_ss.w_m_we[1], dut.u_core.u_ss.w_m_be[1], dut.u_core.u_ss.w_m_rdat);
            end else if (n_dr != 0 && dut.u_core.u_ss.w_m_we[1] && n_pw < 12) begin
                n_pw++;
                $display("frame %0d: then %h <- %h, be %b", frames, dut.u_core.u_ss.w_m_adr[1], dut.u_core.u_ss.w_m_wdat[1], dut.u_core.u_ss.w_m_be[1]);
            end
        end
    end

    // Backup RAM: the file's bytes are words' high half first, as zedboard_sd_save has them
    int    bk_n = 0, bk_q = 0;
    string bk_out;
    logic  bk_we_q = 0;
    always @(posedge clk) begin
        bk_we_q <= |dut.u_core.u_backup.w_we;
        if (|dut.u_core.u_backup.w_we && !bk_we_q) begin
            if (bk_n == 0) $display("frame %0d: the first write to backup RAM, PC %h", frames, dut.w_m_pc);
            bk_n++;
        end
    end
    initial begin
        automatic string s;
        automatic int    fd;
        if ($value$plusargs("BKIN=%s", s)) begin
            #1;
            fd = $fopen(s, "rb");
            if (fd == 0) $fatal(1, "no %s", s);
            for (int i = 0; i < 16384; i++) begin
                dut.u_core.u_backup.r_mem[i][15:8] = 8'($fgetc(fd)); dut.u_core.u_backup.r_mem[i][7:0] = 8'($fgetc(fd));
            end
            $fclose(fd);
        end
    end
    task automatic bk_save();
        automatic int fd;
        if (bk_n == bk_q || !$value$plusargs("BKOUT=%s", bk_out)) return;
        $display("frame %0d: backup RAM, %0d writes", frames, bk_n);
        bk_q = bk_n;
        fd = $fopen(bk_out, "wb");
        for (int i = 0; i < 16384; i++) $fwrite(fd, "%c%c", dut.u_core.u_backup.r_mem[i][15:8], dut.u_core.u_backup.r_mem[i][7:0]);
        $fclose(fd);
    endtask

    int afd = 0;
    always @(posedge clk) if (afd != 0 && dut.w_smp_ce)
        $fwrite(afd, "%c%c%c%c", dut.w_snd_l[7:0], dut.w_snd_l[15:8], dut.w_snd_r[7:0], dut.w_snd_r[15:8]);

    int unsigned press_at [64], n_press = 0;
    logic [11:0] press_btn [64];
    initial begin
        automatic int state_at = -1, state_every = 1_000_000_000, n_frames = 900, every = 30, set_clock = 1, after = 0, fd, c, n = 0, f;
        automatic logic [31:0] done_at = '0, done_is = 32'd1, crc_q = '1;
        automatic bit done = 0;
        automatic string s;
        void'($value$plusargs("FRAMES=%d", n_frames));
        void'($value$plusargs("SHOT=%d", every));
        void'($value$plusargs("STATE=%d", state_at));
        void'($value$plusargs("EVERY=%d", state_every));
        void'($value$plusargs("CLOCK=%d", set_clock));
        void'($value$plusargs("DONE=%h", done_at));
        void'($value$plusargs("DONEIS=%h", done_is));
        void'($value$plusargs("AFTER=%d", after));
        void'($value$plusargs("KIND=%d", want_kind));
        if ($value$plusargs("AREA=%h", r_area)) force dut.r_area = r_area;
        if ($value$plusargs("CART=%d", r_cart)) force dut.r_cart = r_cart;
        for (int k = 0; k < 64; k++) if ($value$plusargs($sformatf("PRESS%0d=%%s", k), s)) begin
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
            if (state_at >= 0 && frames >= state_at && (frames - state_at) % state_every == 0) save_state(frames);
            if (done) after--;
            else if (done_at != 0 && wh(20'(done_at)) == done_is) begin done = 1; $display("frame %0d: the word at %h is %h", frames, done_at, done_is); end
            if (frames % every == 0) begin
                $display("frame %0d: PC %h %h, CRC %h, %0d commands, drive %h, TVMD %h, %0d drawings, IMS %h", frames, dut.w_m_pc, dut.w_s_pc, dut.w_crc, cmds, dut.w_cd_status,
                         dut.u_core.u_ss.u_vdp2.r_tvmd, draws, dut.u_core.u_ss.u_scu.r_ims);
                $display("             sound: CD peak %0d, mix %h %h, MVOL %h, DSP steps %0d, out peak %0d", cd_peak, sc_reg[10'h085][7:0], sc_reg[10'h08D][7:0],
                         dut.u_core.u_ss.u_scsp.u_slot.r_mvol, mpro_n, out_peak);
                cd_peak = 0; out_peak = 0;
                if (prof >= 0 && frames >= prof) prof_line();
                if (snd != 0) snd_line();
                bk_save();
                dma_line();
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
