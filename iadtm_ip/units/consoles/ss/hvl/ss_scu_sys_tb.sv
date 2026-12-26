//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_sys_tb.sv
//  Module:      ss_scu_sys_tb
//  Description:
//      Saturn Gate 4 step 4 (doc/SS_GATE4.md): the SCU's DMA on the whole ss top. The
//      BIOS slot holds sw/cpu/scu.S (+ROM=<hex>), which the master runs: direct and
//      indirect transfers between WRAM-H, VDP1's VRAM, sound RAM and the cartridge,
//      started by DxGO and by V-blank-in, each ending with its interrupt to the master.
//      The memories: BIOS, WRAM-L and WRAM-H as in ss_devregs_tb (i_ce_sys every 2 to
//      2 + CE_GAP clocks, +CE_GAP; C-bus memory after 0 to +LAT clocks); VDP1's VRAM and
//      sound RAM as bytes, answered at once; the cartridge (CS0) reads a pattern of its
//      address and ignores writes.
//
//      With +SND=1 it runs Gate 7 step 1 (doc/SS_GATE7.md, sw/cpu/snd.S, make snd_cpu):
//      the SCU's DMA is not used, so scu_owner is left out, and the checks below are made.
//      Sound RAM then answers after +SLAT_MIN plus 0 to +SLAT clocks (0: at once, as before);
//      with +SCACHE=1 it goes through ss_smem_axi (the ZedBoard's cache) to a DDR model
//      at the board's latency (+DDR_RLAT etc.), each read checked (check scache). With
//      +SFRAME=n the SCSP's enable comes 512 times in n clocks (the board: 1298). +AFTER=n
//      runs n clocks after the program's result instead of 200 (for a program that goes
//      on playing, such as the board's test tones, sw/snd/snd_tone.s).
//      +SND=3 is Gate 7 step 3 (sw/cpu/snd_pcm.S, make scsp_samples): the bench writes
//      the slot engine's every output sample and applied register write to +PCMLOG, the
//      sound stack as it was at the last sample to +PCMSTK and sound RAM to +PCMRAM, for
//      sw/tools/scsp_ref.py; snd_pcm checks that no sample tick found the engine busy.
//      Step 5: built with SCSP_DSP = 1 the DSP runs; the log adds EXTS as the slot engine
//      took it (E) and the DSP's sound RAM reads (R), +PCMDSP gets TEMP, MEMS and EFREG
//      as the last run began, and the CD's audio input is random samples about every
//      1,000 clocks.
//      +SND=2 is Gate 7 step 2 (sw/cpu/snd_irq.S, make snd_irq): snd_cpu is left out and
//      snd_timer is made instead.
//
//      With +FRAMES=<n> it also saves VDP2's frames (Gate 5 step 6, sw/cpu/vdp2.S, make
//      vdp2_frames): the first whole frame after the program's step (PHASE) becomes k goes
//      to frame<k>.rgb, for k = 1 to n, as R, G, B bytes; vdp2_frames.py compares them.
//      +DOT=8 then gives VDP2 its 8 clocks a dot, and +STAY=<n> the frames a step lasts.
//
//      Named checks:
//        scu_result  the master's status is 1 (every step of scu.S passed)
//        scu_owner   the SCU's DMA (C-bus master 0) made C-bus cycles
//        frames      every frame was saved whole, its step unchanged (+FRAMES)
//        scu_hold    a C-bus cycle doesn't change while it waits for ready
//        snd_cpu     (+SND) the 68000 made bus cycles to sound RAM and to the registers
//                    after each SNDON, none while held in reset; it and the B-bus both
//                    asked for sound RAM on the same clock at least once
//        snd_hold    a sound RAM cycle doesn't change while it waits for ready
//        snd_pcm     (+SND=3) samples and writes logged; the slot engine never late
//        snd_timer   (+SND=2) each timer request comes (255 - TIMx) x 2^TxCTL samples
//                    after its TIMx write, or 256 x 2^TxCTL after its last request;
//                    timer A requested with each TACTL 0-7; the 68000 took interrupts
//                    at levels 2, 3, 4 and 6 (its acknowledge cycles) and no other
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_scu_sys_tb
#(  parameter bit SCSP_DSP = 1'b0                // the SCSP's DSP runs (make scsp_samples)
);
`include "ss_defs.svh"

    localparam int SHARED = 32'h100 / 4;        // WRAM-H longword index of the words
    localparam int I_STAT_M = SHARED + 3;
    localparam int I_PHASE = SHARED + 4;
    localparam int I_CFG = SHARED + 8;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int unsigned ce_gap = 0, lat = 0, timeout = 4000000, trace = 0;
    int unsigned frames = 0, dot = 2, stay = 0, snd = 0, slat = 0, slat_min = 0;
    int unsigned scache = 0, sframe = 0, after = 200;
    string rom_file = "scu.hex";

    // i_ce_sys: one clock in 2 to 2 + ce_gap. The other enables as in ss_tb.
    logic ce_sys = 1'b0;
    int   ce_wait = 0;
    always @(negedge clk) begin
        if (ce_wait == 0) begin
            ce_sys  = 1'b1;
            ce_wait = 1 + int'($urandom_range(0, ce_gap));
        end else begin
            ce_sys  = 1'b0;
            ce_wait--;
        end
    end
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce_dot = (n % dot == dot - 1);
    // +SFRAME=n: the SCSP's and 68000's enable exactly 512 times in n clocks, as on the
    // ZedBoard (1298); otherwise every second clock
    logic ce_br = 1'b0;
    int unsigned br_acc = 0;
    always @(posedge clk)
        if (br_acc + 512 >= sframe) begin br_acc <= br_acc + 512 - sframe; ce_br <= 1'b1; end
        else begin br_acc <= br_acc + 512; ce_br <= 1'b0; end
    wire ce_scsp = sframe != 0 ? ce_br : n[0];
    wire ce_68k  = ce_scsp;
    wire ce_smpc = (n[3:0] == 4'd15);

    logic        v1_req, v1_we, v1_gnt, v1_rvalid, v1_rlast;
    logic [19:3] v1_adr;
    logic [3:0]  v1_len;
    logic [63:0] v1_wdat, v1_rdat;
    logic [7:0]  v1_wstrb;
    logic        clk352, cmem_req, cmem_we, cart_req, cart_we;
    logic        s_req, s_we, cd_req, cd_we, sec_req, pix_ce, hs, vs, de, smp_ce;
    logic [4:0]  cmem_rgn, cart_rgn;
    logic [19:0] cmem_ofs;
    logic [24:0] cart_ofs;
    logic [3:0]  cmem_be, cart_be;
    logic [31:0] cmem_wdat, cart_wdat, sec_lba, m_pc, s_pc;
    logic [18:0] s_adr, cd_adr;
    logic [1:0]  s_be, cd_be, owner;
    logic [15:0] s_wdat, cd_wdat, snd_l, snd_r;
    logic [7:0]  r, g, b;
    logic        cmem_ready = 1'b0;
    logic [31:0] cmem_rdat = '0;

    // Sound RAM (512 KB) as bytes (VDP1's memory is in u_v1mem); be[1] is the
    // even byte (bits 15-8). The cartridge reads a pattern of its address.
    logic [7:0]  sm  [524288];
    wire  [15:0] sm_rdat = {sm[{s_adr[18:1], 1'b0}], sm[{s_adr[18:1], 1'b1}]};
    int unsigned s_cnt = 0;                     // clocks left before ready (+SLAT)
    wire         sm_ready = s_req && s_cnt == 0;
    // +SCACHE=1: sound RAM through ss_smem_axi (the ZedBoard's cache and HP2) to a DDR
    // model at the board's latency; sm[] still takes every write, and each read is
    // checked against it
    logic        c_ready, c_err;
    logic [15:0] c_rdat;
    wire         s_ready = scache != 0 ? c_ready : sm_ready;
    wire  [15:0] s_rdat  = scache != 0 ? c_rdat : sm_rdat;
    int unsigned sc_reads = 0, sc_wrong = 0;
    logic [31:0] sc_araddr, sc_awaddr;
    logic [5:0]  sc_arid, sc_rid, sc_awid, sc_wid, sc_bid;
    logic [3:0]  sc_arlen, sc_awlen;
    logic [1:0]  sc_arsize, sc_arburst, sc_rresp, sc_awsize, sc_awburst, sc_bresp;
    logic        sc_arvalid, sc_arready, sc_rlast, sc_rvalid, sc_rready, sc_awvalid, sc_awready;
    logic [63:0] sc_rdata, sc_wdata;
    logic [7:0]  sc_wstrb;
    logic        sc_wlast, sc_wvalid, sc_wready, sc_bvalid, sc_bready;
    ss_smem_axi #(.BASE(32'h0240_0000)) u_scache (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(c_err),
        .i_req(s_req && scache != 0), .i_adr(s_adr), .i_we(s_we), .i_be(s_be),
        .i_wdat(s_wdat), .o_ready(c_ready), .o_rdat(c_rdat),
        .o_araddr(sc_araddr), .o_arid(sc_arid), .o_arlen(sc_arlen), .o_arsize(sc_arsize),
        .o_arburst(sc_arburst), .o_arvalid(sc_arvalid), .i_arready(sc_arready),
        .i_rdata(sc_rdata), .i_rid(sc_rid), .i_rresp(sc_rresp), .i_rlast(sc_rlast),
        .i_rvalid(sc_rvalid), .o_rready(sc_rready), .o_awaddr(sc_awaddr), .o_awid(sc_awid),
        .o_awlen(sc_awlen), .o_awsize(sc_awsize), .o_awburst(sc_awburst),
        .o_awvalid(sc_awvalid), .i_awready(sc_awready), .o_wdata(sc_wdata), .o_wid(sc_wid),
        .o_wstrb(sc_wstrb), .o_wlast(sc_wlast), .o_wvalid(sc_wvalid), .i_wready(sc_wready),
        .i_bid(sc_bid), .i_bresp(sc_bresp), .i_bvalid(sc_bvalid), .o_bready(sc_bready));
    ss_axi_ddr_model #(.BASE(32'h0240_0000), .BYTES(1 << 19), .RLAT(14), .RGAP(1),
                       .WLAT(8)) u_sddr (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(sc_araddr), .i_arid(sc_arid), .i_arlen(sc_arlen), .i_arsize(sc_arsize),
        .i_arburst(sc_arburst), .i_arvalid(sc_arvalid), .o_arready(sc_arready),
        .o_rdata(sc_rdata), .o_rid(sc_rid), .o_rresp(sc_rresp), .o_rlast(sc_rlast),
        .o_rvalid(sc_rvalid), .i_rready(sc_rready), .i_awaddr(sc_awaddr), .i_awid(sc_awid),
        .i_awlen(sc_awlen), .i_awsize(sc_awsize), .i_awburst(sc_awburst),
        .i_awvalid(sc_awvalid), .o_awready(sc_awready), .i_wdata(sc_wdata), .i_wid(sc_wid),
        .i_wstrb(sc_wstrb), .i_wlast(sc_wlast), .i_wvalid(sc_wvalid), .o_wready(sc_wready),
        .o_bid(sc_bid), .o_bresp(sc_bresp), .o_bvalid(sc_bvalid), .i_bready(sc_bready));
    always @(posedge clk) if (scache != 0 && c_ready && !s_we) begin
        sc_reads++;
        if (c_rdat != sm_rdat) begin
            if (sc_wrong < 10) $display("scache: read %05x gave %04x, sound RAM holds %04x",
                                        s_adr, c_rdat, sm_rdat);
            sc_wrong++;
        end
    end
    wire  [31:0] cart_rdat = {cart_ofs[15:2], 2'b00, ~cart_ofs[15:2], 2'b11} ^ 32'h5A3C_96E1;
    always @(posedge clk) begin
        if (s_req && !sm_ready) s_cnt <= s_cnt - 1;
        if (sm_ready) s_cnt <= slat_min + $urandom_range(0, slat);
        if (s_ready && s_we) begin
            if (s_be[1]) sm[{s_adr[18:1], 1'b0}] <= s_wdat[15:8];
            if (s_be[0]) sm[{s_adr[18:1], 1'b1}] <= s_wdat[7:0];
        end
    end

    ss #(.SCSP_DSP(SCSP_DSP)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat), .o_cmem_burst(),
        .i_cmem_ready(cmem_ready), .i_cmem_rdat(cmem_rdat),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(cart_rdat),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_ready), .i_smem_rdat(s_rdat),
        .o_cdmem_req(cd_req), .o_cdmem_adr(cd_adr), .o_cdmem_we(cd_we),
        .o_cdmem_be(cd_be), .o_cdmem_wdat(cd_wdat), .i_cdmem_ready(cd_req),
        .i_cdmem_rdat(16'h0),
        .o_sec_req(sec_req), .o_sec_lba(sec_lba), .i_sec_ack(1'b0), .i_sec_valid(1'b0),
        .i_sec_dat(8'h0), .i_sec_done(1'b0), .i_disc_present(1'b0),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de),
        .o_smp_ce(smp_ce), .o_snd_l(snd_l), .o_snd_r(snd_r),
        .i_pad1(16'h0), .i_pad2(16'h0), .i_reset_btn(1'b0),
        .o_m_pc(m_pc), .o_s_pc(s_pc), .o_bus_owner(owner));

    ss_v1mem_model u_v1mem (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(v1_req), .i_we(v1_we), .i_adr(v1_adr),
        .i_len(v1_len), .i_wdat(v1_wdat), .i_wstrb(v1_wstrb), .o_gnt(v1_gnt),
        .o_rvalid(v1_rvalid), .o_rlast(v1_rlast), .o_rdat(v1_rdat));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    // +SND: the 68000's cycles, counted by SNDON (1, 2); the sound RAM port held.
    int   c_ram[3] = '{0, 0, 0}, c_reg[3] = '{0, 0, 0}, c_held = 0, both_asked = 0, sndons = 0;
    logic snd_on_q = 1'b0, s_wait_q = 1'b0;
    logic [18:0] s_adr_q; logic s_we_q; logic [1:0] s_be_q; logic [15:0] s_wdat_q;
    always @(posedge clk) if (rst_n) begin
        if (dut.w_snd_on && !snd_on_q) sndons = sndons + 1;
        snd_on_q <= dut.w_snd_on;
        if (dut.u_scsp.w_c_ram && dut.u_scsp.w_cm_ready) c_ram[sndons > 2 ? 2 : sndons]++;
        if (dut.u_scsp.w_c_reg && dut.u_scsp.w_cr_ready) c_reg[sndons > 2 ? 2 : sndons]++;
        if (!dut.w_snd_on && !dut.u_scsp.w_as_n) c_held++;
        if (dut.u_scsp.w_c_ram && dut.u_scsp.w_bm_req) both_asked++;
        if (s_wait_q && (!s_req || s_adr != s_adr_q || s_we != s_we_q || s_be != s_be_q ||
                         (s_we && s_wdat != s_wdat_q))) fail("snd_hold");
        s_wait_q <= s_req && !s_ready;
        s_adr_q <= s_adr; s_we_q <= s_we; s_be_q <= s_be; s_wdat_q <= s_wdat;
    end

    // +SND=2: each timer request against the manual's formula, in samples
    int   t_since[3] = '{0, 0, 0}, t_val[3] = '{-1, -1, -1};   // -1 none, 256: free-running
    int   t_checked = 0, t_wrong = 0, iacks[8] = '{0, 0, 0, 0, 0, 0, 0, 0};
    logic [7:0] t_ctl_seen = '0;
    logic iack_q = 1'b0;
    always @(posedge clk) if (rst_n && snd == 2) begin
        for (int t = 0; t < 3; t++) begin
            int ctl;
            ctl = int'(dut.u_scsp.u_ctl.w_ctl[t]);
            if (dut.u_scsp.u_ctl.w_load[t]) begin
                t_since[t] = 0;
                t_val[t]   = int'(dut.u_scsp.u_ctl.w_val[t]);   // TxCTL takes effect with it
            end else begin
                if (dut.u_scsp.u_ctl.o_smp) t_since[t]++;
                if (dut.u_scsp.u_ctl.w_fire[t]) begin
                    int want;
                    want = (t_val[t] == 256 ? 256 : 255 - t_val[t]) << ctl;
                    if (t_val[t] >= 0) begin
                        t_checked++;
                        if (t_since[t] != want) begin
                            t_wrong++;
                            $display("FAIL snd_timer: timer %c TxCTL %0d after %0d samples, want %0d",
                                     8'h41 + t, ctl, t_since[t], want);
                        end
                        if (t == 0) t_ctl_seen[ctl] = 1'b1;
                    end
                    t_since[t] = 0;
                    t_val[t]   = 256;
                end
            end
        end
        if (!dut.u_scsp.w_as_n && dut.u_scsp.w_fc == 3'b111 && !iack_q)
            iacks[dut.u_scsp.w_adr[3:1]]++;
        iack_q <= !dut.u_scsp.w_as_n && dut.u_scsp.w_fc == 3'b111;
    end

    // +SND=3: the slot engine's samples and writes, for sw/tools/scsp_ref.py
    int          pcm_fd = 0, pcm_ticks = 0, pcm_writes = 0, pcm_dreads = 0, pcm_runs = 0;
    int          pcm_busy = 0, pcm_most = 0, pcm_most_step = 0;
    // in that sample: sound RAM accesses by master (B-bus, 68000, DMA, slots, DSP), and with
    // +SCACHE the cache's misses and the clocks they took
    int          win_acc[5], most_acc[5], win_miss = 0, most_miss = 0, win_mclk = 0, most_mclk = 0;
    logic        sc_st_q = 1'b0;
    logic [15:0] pcm_stk [64];
    logic [23:0] pcm_dsp [176];
    always @(posedge clk) if (rst_n && snd == 3 && pcm_fd != 0) begin
        if (dut.u_scsp.o_smp_ce) begin
            $fdisplay(pcm_fd, "O %04x %04x", dut.u_scsp.o_l, dut.u_scsp.o_r);
            pcm_ticks++;
            for (int w = 0; w < 32; w++) begin
                pcm_stk[2 * w]     = dut.u_scsp.u_slot.r_stk_e[w];
                pcm_stk[2 * w + 1] = dut.u_scsp.u_slot.r_stk_o[w];
            end
        end
        if (dut.u_scsp.u_slot.w_apply) begin
            $fdisplay(pcm_fd, "W %03x %x %08x", dut.u_scsp.u_slot.w_ap_idx,
                      dut.u_scsp.u_slot.w_ap_be, dut.u_scsp.u_slot.w_ap_wdat);
            pcm_writes++;
        end
        // the slot engine's longest sample: clocks from a tick until it is idle again
        if (dut.u_scsp.u_slot.o_smp_ce) begin
            pcm_busy = 1; win_miss = 0; win_mclk = 0;
            for (int k = 0; k < 5; k++) win_acc[k] = 0;
        end else if (pcm_busy != 0 && dut.u_scsp.u_slot.r_e != 0) pcm_busy++;
        else if (pcm_busy != 0) begin
            if (pcm_busy > pcm_most) begin
                pcm_most = pcm_busy; pcm_most_step = {sm[19'h7FF08], sm[19'h7FF09]};
                most_acc = win_acc; most_miss = win_miss; most_mclk = win_mclk;
            end
            pcm_busy = 0;
        end
        if (pcm_busy != 0) begin
            for (int k = 0; k < 5; k++)
                if (dut.u_scsp.w_mg[k] && s_ready) win_acc[k]++;
            if (sc_arvalid && !sc_st_q) win_miss++;         // a line read asked for
            if (sc_arvalid || sc_rready) win_mclk++;        // until its last beat
        end
        sc_st_q = sc_arvalid;
        if (dut.u_scsp.u_slot.w_xtake)
            $fdisplay(pcm_fd, "E %04x %04x", dut.u_scsp.u_slot.r_xl, dut.u_scsp.u_slot.r_xr);
        if (dut.u_scsp.u_dsp.w_rdone) begin
            $fdisplay(pcm_fd, "R %05x %04x", dut.u_scsp.u_dsp.o_m_adr,
                      dut.u_scsp.u_dsp.i_m_rdat);
            pcm_dreads++;
        end
        if (dut.u_scsp.u_dsp.w_go) begin          // TEMP, MEMS, EFREG as a run begins
            pcm_runs++;
            for (int i = 0; i < 128; i++)
                pcm_dsp[i] = {dut.u_scsp.u_dsp.r_t2[i], dut.u_scsp.u_dsp.r_t1[i],
                              dut.u_scsp.u_dsp.r_t0[i]};
            for (int i = 0; i < 32; i++)
                pcm_dsp[128 + i] = {dut.u_scsp.u_dsp.r_m2[i], dut.u_scsp.u_dsp.r_m1[i],
                                    dut.u_scsp.u_dsp.r_m0[i]};
            for (int i = 0; i < 16; i++)
                pcm_dsp[160 + i] = {8'd0, dut.u_scsp.u_dsp.r_eh[i], dut.u_scsp.u_dsp.r_el[i]};
        end
    end

    // +SND=3: the CD's audio for EXTS, a stereo sample about every 1,000 clocks, not in
    // step with the SCSP's samples
    logic        cd_ce = 1'b0;
    logic [15:0] cd_l = '0, cd_r = '0;
    int unsigned cd_wait = 0;
    always @(posedge clk) begin
        cd_ce <= 1'b0;
        if (snd == 3) begin
            if (cd_wait == 0) begin
                cd_ce   <= 1'b1;
                cd_l    <= 16'($urandom);
                cd_r    <= 16'($urandom);
                cd_wait <= $urandom_range(900, 1100);
            end else cd_wait <= cd_wait - 1;
        end
    end
    initial begin
        force dut.w_cdda_ce = cd_ce;
        force dut.w_cdda_l  = cd_l;
        force dut.w_cdda_r  = cd_r;
    end

    task automatic pcm_dump();
        string f;
        int    fd;
        $fclose(pcm_fd);
        if ($value$plusargs("PCMSTK=%s", f)) begin
            fd = $fopen(f, "w");
            for (int w = 0; w < 64; w++) $fdisplay(fd, "%04x", pcm_stk[w]);
            $fclose(fd);
        end
        if ($value$plusargs("PCMDSP=%s", f)) begin
            fd = $fopen(f, "w");
            $fdisplay(fd, "%0d", pcm_runs);
            for (int w = 0; w < 176; w++) $fdisplay(fd, "%06x", pcm_dsp[w]);
            $fclose(fd);
        end
        if ($value$plusargs("PCMRAM=%s", f)) begin
            fd = $fopen(f, "wb");
            for (int a = 0; a < 524288; a++) $fwrite(fd, "%c", sm[a]);
            $fclose(fd);
        end
    endtask

    // Memories: BIOS (512 KB), WRAM-L and WRAM-H (1 MB each); backup RAM reads 0.
    logic [31:0] bios  [131072];
    logic [31:0] wraml [262144];
    logic [31:0] wramh [262144];

    function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] d,
                                          input logic [3:0] be);
        for (int k = 0; k < 4; k++) if (be[k]) old[8*k +: 8] = d[8*k +: 8];
        return old;
    endfunction

    int cycles = 0, dma_cycles = 0;
    initial begin
        logic [4:0] rg; logic [19:0] of; logic w; logic [3:0] be; logic [31:0] d;
        forever begin
            @(negedge clk);
            cmem_ready = 1'b0;
            if (cmem_req) begin
                rg = cmem_rgn; of = cmem_ofs; w = cmem_we; be = cmem_be; d = cmem_wdat;
                repeat ($urandom_range(0, lat)) begin
                    @(negedge clk);
                    if (!cmem_req || cmem_rgn != rg || cmem_ofs != of || cmem_we != w ||
                        cmem_be != be || (w && cmem_wdat != d)) fail("scu_hold");
                end
                cmem_rdat = '0;
                case (rg)
                    SS_RGN_BIOS:  cmem_rdat = bios[of[18:2]];
                    SS_RGN_WRAML: if (w) wraml[of[19:2]] = merge(wraml[of[19:2]], d, be);
                                  else   cmem_rdat = wraml[of[19:2]];
                    SS_RGN_WRAMH: if (w) wramh[of[19:2]] = merge(wramh[of[19:2]], d, be);
                                  else   cmem_rdat = wramh[of[19:2]];
                    default: ;
                endcase
                cmem_ready = 1'b1;
                cycles++;
                if (owner == 2'd0) dma_cycles++;
                if (trace) $display("mem %0t owner %0d rgn %0d ofs %05x %s be %x %08x",
                                    $time, owner, rg, of, w ? "W" : "R", be,
                                    w ? d : cmem_rdat);
            end
        end
    end

    // The frames: one file a step, opened at the end of V-blank, closed at the next one.
    int   file = 0, dots = 0, saved = 0;
    logic [31:0] file_phase;
    logic vb_q = 1'b1;
    always @(posedge clk) if (rst_n) begin
        vb_q <= dut.u_vdp2.o_vblank;
        if (vb_q && !dut.u_vdp2.o_vblank && saved < int'(frames) &&
            wramh[I_PHASE] == 32'(saved + 1)) begin
            file       = $fopen($sformatf("frame%0d.rgb", saved + 1), "wb");
            file_phase = wramh[I_PHASE];
            dots       = 0;
        end
        if (file != 0 && pix_ce && de) begin
            $fwrite(file, "%c%c%c", r, g, b);
            dots++;
        end
        // The last line's dots leave VDP2 a few clocks after its H-blank, long before the
        // vertical sync, which ends the file.
        if (file != 0 && vs) begin
            $fclose(file);
            file = 0;
            saved++;
            $display("frame %0d: %0d dots", saved, dots);
            if (wramh[I_PHASE] != file_phase) fail("frames (its step changed)");
        end
    end

    initial begin
        int clocks = 0, done_at = 0;
        void'($value$plusargs("CE_GAP=%d", ce_gap));
        void'($value$plusargs("LAT=%d", lat));
        void'($value$plusargs("TIMEOUT=%d", timeout));
        void'($value$plusargs("ROM=%s", rom_file));
        void'($value$plusargs("TRACE=%d", trace));
        void'($value$plusargs("FRAMES=%d", frames));
        void'($value$plusargs("DOT=%d", dot));
        void'($value$plusargs("STAY=%d", stay));
        void'($value$plusargs("SND=%d", snd));
        if (snd == 3) begin
            string f;
            if ($value$plusargs("PCMLOG=%s", f)) pcm_fd = $fopen(f, "w");
        end
        void'($value$plusargs("SLAT=%d", slat));
        void'($value$plusargs("SLAT_MIN=%d", slat_min));
        void'($value$plusargs("SCACHE=%d", scache));
        void'($value$plusargs("SFRAME=%d", sframe));
        void'($value$plusargs("AFTER=%d", after));
        for (int k = 0; k < 131072; k++) bios[k] = '0;
        for (int k = 0; k < 262144; k++) begin wraml[k] = '0; wramh[k] = '0; end
        for (int k = 0; k < 524288; k++) sm[k] = '0;
        wramh[I_CFG] = stay;
        $readmemh(rom_file, bios);
        $display("ss_scu_sys_tb: ROM %s, CE_GAP %0d, LAT %0d, SLAT %0d", rom_file, ce_gap,
                 lat, slat);
        repeat (8) @(posedge clk);
        rst_n <= 1'b1;
        while (wramh[I_STAT_M] == 0 && clocks < timeout) begin
            @(posedge clk);
            clocks++;
        end
        done_at = clocks;
        repeat (after) @(posedge clk);
        $display("check scu_result: STAT_M %08x at step %0d after %0d clocks, %0d memory cycles",
                 wramh[I_STAT_M], wramh[I_PHASE], done_at, cycles);
        if (wramh[I_STAT_M] != 1) fail("scu_result");
        if (snd == 0) begin
            $display("check scu_owner: %0d C-bus cycles by the SCU's DMA", dma_cycles);
            if (dma_cycles == 0) fail("scu_owner");
        end else if (snd == 2) begin
            $display("check snd_timer: %0d requests timed, %0d wrong; timer A's TACTL seen %b; 68000 acknowledges by level %p; its RESULT %04x STEP %0d",
                     t_checked, t_wrong, t_ctl_seen, iacks, {sm[19'h7FF02], sm[19'h7FF03]},
                     {sm[19'h7FF08], sm[19'h7FF09]});
            if (t_checked == 0 || t_wrong != 0 || t_ctl_seen != 8'hFF || iacks[2] == 0 ||
                iacks[3] == 0 || iacks[4] == 0 || iacks[6] == 0 || iacks[1] != 0 ||
                iacks[5] != 0 || iacks[7] != 0) fail("snd_timer");
        end else if (snd == 3) begin
            $display("check snd_pcm: 68000 RESULT %04x STEP %0d; %0d samples and %0d register writes logged; %0d DSP runs, %0d DSP reads; %0d ticks found the slot engine busy; its longest sample %0d clocks (scene %0d)",
                     {sm[19'h7FF02], sm[19'h7FF03]}, {sm[19'h7FF08], sm[19'h7FF09]},
                     pcm_ticks, pcm_writes, pcm_runs, pcm_dreads, dut.u_scsp.u_slot.o_ovr,
                     pcm_most, pcm_most_step);
            $display("check snd_pcm_mem: in the longest sample, sound RAM accesses by the B-bus %0d, 68000 %0d, DMA %0d, slots %0d, DSP %0d; cache misses %0d taking %0d clocks",
                     most_acc[0], most_acc[1], most_acc[2], most_acc[3], most_acc[4], most_miss,
                     most_mclk);
            if (pcm_fd != 0) pcm_dump();
            if (pcm_ticks == 0 || pcm_writes == 0 || dut.u_scsp.u_slot.o_ovr != 0)
                fail("snd_pcm");
        end else begin
            $display("check snd_cpu: 68000 RESULT %04x STEP %0d RUNS %0d; cycles to sound RAM %0d, %0d, to the registers %0d, %0d (first and second SNDON), %0d while in reset; both asked %0d times",
                     {sm[19'h7FF02], sm[19'h7FF03]}, {sm[19'h7FF08], sm[19'h7FF09]},
                     {sm[19'h7FF00], sm[19'h7FF01]}, c_ram[1], c_ram[2], c_reg[1], c_reg[2],
                     c_held, both_asked);
            if (c_ram[1] == 0 || c_ram[2] == 0 || c_reg[1] == 0 || c_reg[2] == 0 ||
                c_held != 0 || both_asked == 0) fail("snd_cpu");
        end
        if (scache != 0) begin
            int diff = 0;
            for (int k = 0; k < 524288; k++) if (u_sddr.mem[k] != sm[k]) diff++;
            $display("check scache: %0d reads through the cache, %0d wrong; %0d bytes of the DDR differ from sound RAM; %0d bad addresses, %0d protocol errors, error flag %b",
                     sc_reads, sc_wrong, diff, u_sddr.n_bad, u_sddr.n_proto, c_err);
            if (sc_reads == 0 || sc_wrong != 0 || diff != 0 || u_sddr.n_bad != 0 ||
                u_sddr.n_proto != 0 || c_err) fail("scache");
        end
        if (frames != 0) $display("check frames: %0d of %0d saved", saved, frames);
        if (saved != int'(frames)) fail("frames");
        if (errors != 0) $fatal(1, "ss_scu_sys_tb: %0d failures", errors);
        $display("ss_scu_sys_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
