//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_devregs_tb.sv
//  Module:      ss_devregs_tb
//  Description:
//      Saturn Gate 3 step 3 (doc/SS_GATE3.md): the device registers on the whole ss top.
//      The BIOS slot holds sw/cpu/devregs.S (+ROM=<hex>), which the master runs. The top
//      is built with CD_PERIOD 2000 and CD_CMD_CLOCKS 200 (SMPC clocks), so the CD block
//      reports every 32,000 clocks here. The memory model is ss_smpc_sys_tb's. i_ce_sys
//      comes every 2 to 2 + CE_GAP clocks (+CE_GAP) and memory answers after 0 to +LAT
//      clocks; the dot clock is every other clock, so a frame is 263 x 427 x 2 clocks.
//
//      Named checks:
//        devregs_result  the master's status is 1 (every step of devregs.S passed)
//        devregs_timing  VDP2's pulses, the bench running on to the second V-blank
//                        end: o_vblank_in and o_vblank_out once a frame, o_hblank_in
//                        once a line, each one clock long; a line 427 dots, a frame 263
//                        lines (TVMD's HRESO 0)
//        devregs_draw    VDP1's o_draw_end pulsed twice (the two PTMR writes)
//        devregs_v1      VDP2 tells VDP1 of the frame change as V-blank's last line starts,
//                        and of the erase as its second does, once a frame each
//        devregs_hold    a memory cycle doesn't change while it waits for ready
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_devregs_tb;
`include "ss_defs.svh"

    localparam int SHARED = 32'h100 / 4;        // WRAM-H longword index of the words
    localparam int I_STAT_M = SHARED + 3;
    localparam int I_PHASE = SHARED + 4;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int unsigned ce_gap = 0, lat = 0, timeout = 3000000, trace = 0;
    string rom_file = "devregs.hex";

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
    wire ce_dot = n[0], ce_scsp = n[0], ce_68k = (n[1:0] == 2'd3);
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

    ss #(.CD_PERIOD(2000), .CD_CMD_CLOCKS(200)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat), .o_cmem_burst(),
        .i_cmem_ready(cmem_ready), .i_cmem_rdat(cmem_rdat),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(32'hFFFF_FFFF),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_req), .i_smem_rdat(16'h0),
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

    // Memories: BIOS (512 KB), WRAM-L and WRAM-H (1 MB each); backup RAM reads 0.
    logic [31:0] bios  [131072];
    logic [31:0] wraml [262144];
    logic [31:0] wramh [262144];

    function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] d,
                                          input logic [3:0] be);
        for (int k = 0; k < 4; k++) if (be[k]) old[8*k +: 8] = d[8*k +: 8];
        return old;
    endfunction

    int cycles = 0;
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
                        cmem_be != be || (w && cmem_wdat != d)) fail("devregs_hold");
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
                if (trace) $display("mem %0t owner %0d rgn %0d ofs %05x %s be %x %08x",
                                    $time, owner, rg, of, w ? "W" : "R", be,
                                    w ? d : cmem_rdat);
            end
        end
    end

    // VDP2's timing pulses and VDP1's draw end, counted in i_ce_dot.
    int v1_ch = 0, v1_er = 0, vb_in = 0, vb_out = 0, hb_in = 0, draws = 0, dots = 0, line_dots = -1;
    int lines = 0, frame_dots = -1;
    logic vbi_q = 1'b0, vbo_q = 1'b0, hbi_q = 1'b0, draw_q = 1'b0;
    always @(posedge clk) if (rst_n) begin
        if (ce_dot) dots <= dots + 1;
        if (dut.w_vblank_in  && vbi_q) fail("devregs_timing: o_vblank_in 2 clocks");
        if (dut.w_vblank_out && vbo_q) fail("devregs_timing: o_vblank_out 2 clocks");
        if (dut.w_hblank_in  && hbi_q) fail("devregs_timing: o_hblank_in 2 clocks");
        if (dut.w_vblank_in) vb_in <= vb_in + 1;
        if (dut.w_hblank_in) begin
            hb_in <= hb_in + 1;
            lines <= lines + 1;
            if (line_dots >= 0 && dots - line_dots != 427)
                fail($sformatf("devregs_timing: a line of %0d dots", dots - line_dots));
            line_dots <= dots;
        end
        if (dut.w_vblank_out) begin
            vb_out <= vb_out + 1;
            if (frame_dots >= 0 && lines != 263)
                fail($sformatf("devregs_timing: a frame of %0d lines", lines));
            if (frame_dots >= 0 && dots - frame_dots != 263 * 427)
                fail($sformatf("devregs_timing: a frame of %0d dots", dots - frame_dots));
            frame_dots <= dots;
            lines <= 0;
        end
        if (dut.w_draw_end && !draw_q) draws <= draws + 1;
        if (dut.w_v1_change) begin
            v1_ch <= v1_ch + 1;
            if (dut.u_vdp2.r_line != 9'd262 || !dut.w_vblank) fail("devregs_v1: the change's line");
        end
        if (dut.w_v1_vberase) begin
            v1_er <= v1_er + 1;
            if (dut.u_vdp2.r_line != dut.u_vdp2.w_vact + 9'd1) fail("devregs_v1: the erase's line");
        end
        vbi_q <= dut.w_vblank_in; vbo_q <= dut.w_vblank_out; hbi_q <= dut.w_hblank_in;
        draw_q <= dut.w_draw_end;
    end

    initial begin
        int clocks = 0, done_at = 0;
        void'($value$plusargs("CE_GAP=%d", ce_gap));
        void'($value$plusargs("LAT=%d", lat));
        void'($value$plusargs("TIMEOUT=%d", timeout));
        void'($value$plusargs("ROM=%s", rom_file));
        void'($value$plusargs("TRACE=%d", trace));
        for (int k = 0; k < 131072; k++) bios[k] = '0;
        for (int k = 0; k < 262144; k++) begin wraml[k] = '0; wramh[k] = '0; end
        $readmemh(rom_file, bios);
        $display("ss_devregs_tb: ROM %s, CE_GAP %0d, LAT %0d", rom_file, ce_gap, lat);
        repeat (8) @(posedge clk);
        rst_n <= 1'b1;
        while (wramh[I_STAT_M] == 0 && clocks < timeout) begin
            @(posedge clk);
            clocks++;
        end
        done_at = clocks;
        // then on to the second V-blank end, so one whole frame is timed
        while (vb_out < 2 && clocks < timeout) begin
            @(posedge clk);
            clocks++;
        end
        repeat (200) @(posedge clk);
        $display("check devregs_result: STAT_M %08x at step %0d after %0d clocks, %0d memory cycles",
                 wramh[I_STAT_M], wramh[I_PHASE], done_at, cycles);
        if (wramh[I_STAT_M] != 1) fail("devregs_result");
        $display("check devregs_timing: %0d V-blank starts, %0d ends, %0d H-blank starts",
                 vb_in, vb_out, hb_in);
        if (vb_in < 2 || vb_out < 2 || hb_in < 2 * 263) fail("devregs_timing: too few pulses");
        $display("check devregs_draw: %0d draw ends", draws);
        if (draws != 2) fail("devregs_draw");
        $display("check devregs_v1: %0d changes, %0d erases", v1_ch, v1_er);
        if (v1_ch != vb_out || v1_er != vb_in) fail("devregs_v1: not one a frame");
        if (errors != 0) $fatal(1, "ss_devregs_tb: %0d failures", errors);
        $display("ss_devregs_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
